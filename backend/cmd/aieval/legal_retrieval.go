package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"slices"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/eval"
	legaldomain "github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	legalpostgres "github.com/romodevx/control-contable/backend/internal/legalcorpus/infra/postgres"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

// retrievalEvalUserID is the synthetic principal the read-only corpus
// transactions run as; the corpus tables are global, so no user row backs it.
const retrievalEvalUserID = "0199d4a2-0000-7000-8000-0000000ae7a1"

var errNoActiveCorpus = errors.New("no active legal corpus")

// retrievalRepository is the legal corpus read surface the retrieval eval needs.
type retrievalRepository interface {
	legaldomain.PassageSearch
	ActiveVersion(ctx context.Context, fiscalYear int) (string, bool, error)
}

type corpusBackend struct {
	tx   tx.Manager
	repo retrievalRepository
}

type corpusOpener func(dsn string) (corpusBackend, func() error, error)

func openPostgresCorpus(dsn string) (corpusBackend, func() error, error) {
	pool, err := pgdb.Open(dsn)
	if err != nil {
		return corpusBackend{}, nil, fmt.Errorf("open corpus database: %w", err)
	}
	txm, err := pgdb.NewTxManager(pool)
	if err != nil {
		return corpusBackend{}, nil, errors.Join(err, pool.Close())
	}
	repo, err := legalpostgres.NewRepository(legaldomain.MaxSearchResults)
	if err != nil {
		return corpusBackend{}, nil, errors.Join(err, pool.Close())
	}
	return corpusBackend{tx: txm, repo: repo}, pool.Close, nil
}

// retrievalCase is one FTS golden row; fiscal_year is optional and falls
// back to -fiscal-year (or the current year).
type retrievalCase struct {
	ID           string   `json:"id"`
	Query        string   `json:"query"`
	ExpectedKeys []string `json:"expected_keys"`
	FiscalYear   int      `json:"fiscal_year"`
}

type retrievalResult struct {
	found, expected int
	corpusVersion   string
	retrieved       map[string][]string
	latencies       []int64
}

// evaluateRetrieval searches the active corpus of each case's fiscal year in
// a read-only transaction and counts expected keys found in the first eight
// results (micro-averaged recall@8). Time: O(cases × search); space: O(cases × 8).
func evaluateRetrieval(ctx context.Context, txm tx.Manager, repo retrievalRepository, cases []retrievalCase, defaultYear int, now func() time.Time) (retrievalResult, error) {
	result := retrievalResult{retrieved: make(map[string][]string, len(cases))}
	var versions []string
	for _, c := range cases {
		year := c.FiscalYear
		if year == 0 {
			year = defaultYear
		}
		var keys []string
		var version string
		started := now()
		err := txm.ReadOnly(ctx, retrievalEvalUserID, func(ctx context.Context) error {
			active, ok, err := repo.ActiveVersion(ctx, year)
			if err != nil {
				return err
			}
			if !ok {
				return fmt.Errorf("%w for fiscal year %d", errNoActiveCorpus, year)
			}
			version = active
			passages, err := repo.Search(ctx, c.Query, legaldomain.SearchFilter{FiscalYear: year}, legaldomain.MaxSearchResults)
			for _, passage := range passages {
				keys = append(keys, passage.PassageKey)
			}
			return err
		})
		if err != nil {
			return retrievalResult{}, fmt.Errorf("retrieval case %s: %w", c.ID, err)
		}
		result.latencies = append(result.latencies, now().Sub(started).Milliseconds())
		versions = append(versions, version)
		result.retrieved[c.ID] = keys
		found, expected := hitsAtK(c.ExpectedKeys, keys, legaldomain.MaxSearchResults)
		result.found += found
		result.expected += expected
	}
	result.corpusVersion = strings.Join(sortedUnique(versions), ",")
	return result, nil
}

// hitsAtK counts distinct expected keys present in the first k results.
func hitsAtK(expected, actual []string, k int) (found, wanted int) {
	unique := sortedUnique(expected)
	top := actual[:min(k, len(actual))]
	for _, key := range unique {
		if slices.Contains(top, key) {
			found++
		}
	}
	return found, len(unique)
}

func runLegalRetrieval(ctx context.Context, opts runOptions, out io.Writer, now func() time.Time, open corpusOpener) error {
	dsn := strings.TrimSpace(os.Getenv("DATABASE_URL"))
	if dsn == "" {
		return errors.New("DATABASE_URL is required for -mode legal-retrieval (the cc_app runtime role is enough)")
	}
	cases, label, err := decodeLegalSet[retrievalCase](opts.legalDir, retrievalSetFile)
	if err != nil {
		return err
	}
	backend, closeCorpus, err := open(dsn)
	if err != nil {
		return err
	}
	year := opts.fiscalYear
	if year == 0 {
		year = now().Year()
	}
	result, err := evaluateRetrieval(ctx, backend.tx, backend.repo, cases, year, now)
	err = errors.Join(err, closeCorpus())
	if err != nil {
		return err
	}
	// Retrieval calls no model, so every run is a real measurement: it gates
	// once the labels are accepted.
	report := legalReport{
		Mode: modeLegalRetrieval, Live: true, LabelStatus: label, Cases: len(cases),
		CorpusVersion: result.corpusVersion, LatencyP95Millis: eval.Percentile(result.latencies, 95),
		Thresholds: []thresholdResult{
			rateThreshold("retrieval_recall_at_8", result.found, result.expected, targetRetrievalRecall),
		},
	}
	return writeLegalReport(out, finalizeReport(report))
}
