// Package postgres persists reviewed corpus datasets and performs owner-only lifecycle changes.
package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"regexp"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/loader"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/refs"
	"github.com/romodevx/control-contable/backend/migrations"
)

// Load validates first, then inserts the entire draft atomically under cc_legal_loader.
func Load(ctx context.Context, db *sql.DB, data loader.Dataset) error {
	if err := loader.ValidateDataset(data); err != nil {
		return fmt.Errorf("validate corpus before load: %w", err)
	}
	if err := migrations.RequireOwner(ctx, db); err != nil {
		return fmt.Errorf("corpus load requires cc_owner connection: %w", err)
	}
	year, err := loader.ParseFiscalYear(data.Manifest.Version)
	if err != nil {
		return fmt.Errorf("parse corpus fiscal year: %w", err)
	}
	digest, err := loader.ContentDigest(data)
	if err != nil {
		return fmt.Errorf("compute corpus content digest: %w", err)
	}
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin corpus load: %w", err)
	}
	defer func() { _ = tx.Rollback() }()
	if _, err := tx.ExecContext(ctx, "SET LOCAL ROLE cc_legal_loader"); err != nil {
		return fmt.Errorf("set corpus loader role: %w", err)
	}
	var id, status string
	var storedDigest sql.NullString
	err = tx.QueryRowContext(ctx, "SELECT id,status,content_digest FROM corpus_versions WHERE fiscal_year=$1 AND version=$2 FOR UPDATE", year, data.Manifest.Version).Scan(&id, &status, &storedDigest)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return fmt.Errorf("find corpus version: %w", err)
	}
	if !errors.Is(err, sql.ErrNoRows) {
		if status != "draft" {
			return fmt.Errorf("corpus version %s is %s", data.Manifest.Version, status)
		}
		match, err := rowsMatch(ctx, tx, id, data, digest, storedDigest)
		if err != nil {
			return fmt.Errorf("compare existing corpus rows: %w", err)
		}
		if match {
			if err := replaceRuleRefs(ctx, tx, id, data.RuleRefs); err != nil {
				return fmt.Errorf("refresh draft rule refs: %w", err)
			}
			return tx.Commit()
		}
		return fmt.Errorf("draft corpus version %s already contains different content", data.Manifest.Version)
	}
	if err := tx.QueryRowContext(ctx, "INSERT INTO corpus_versions (fiscal_year,version,content_digest) VALUES ($1,$2,$3) RETURNING id", year, data.Manifest.Version, digest).Scan(&id); err != nil {
		return fmt.Errorf("create draft corpus version: %w", err)
	}
	for _, doc := range data.Manifest.Documents {
		var docID string
		query := "INSERT INTO corpus_documents (corpus_version_id,code,publisher,dof_date,effective_from,official_url,source_sha256,retrieved_at) VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id"
		if err := tx.QueryRowContext(ctx, query, id, doc.Code, doc.Publisher, doc.DOFDate, doc.EffectiveFrom, doc.OfficialURL, doc.SHA256, doc.RetrievedAt).Scan(&docID); err != nil {
			return fmt.Errorf("insert document %s: %w", doc.Code, err)
		}
		for _, passage := range data.Passages {
			if passage.DocumentCode != doc.Code {
				continue
			}
			query := "INSERT INTO corpus_passages (document_id,passage_key,reference,ordinal,text,normalized_text,content_sha256) VALUES ($1,$2,$3,$4,$5,$6,$7)"
			_, err := tx.ExecContext(ctx, query, docID, passage.Key, passage.Reference, passage.Ordinal, passage.Text, passage.NormalizedText, passage.SHA256)
			if err != nil {
				return fmt.Errorf("insert passage %s: %w", passage.Key, err)
			}
		}
	}
	if err := replaceRuleRefs(ctx, tx, id, data.RuleRefs); err != nil {
		return err
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit corpus load: %w", err)
	}
	return nil
}

func replaceRuleRefs(ctx context.Context, tx *sql.Tx, versionID string, entries []refs.Entry) error {
	if _, err := tx.ExecContext(ctx, "DELETE FROM rule_legal_refs WHERE corpus_version_id=$1", versionID); err != nil {
		return fmt.Errorf("delete draft rule refs: %w", err)
	}
	for _, entry := range entries {
		for _, key := range entry.Keys {
			_, err := tx.ExecContext(ctx, `INSERT INTO rule_legal_refs
				(corpus_version_id,regime_code,person_type,category_code,passage_key,confidence)
				VALUES ($1,$2,$3,$4,$5,$6)`, versionID, entry.RegimeCode, entry.PersonType,
				entry.Category, key, entry.Confidence)
			if err != nil {
				return fmt.Errorf("insert rule legal ref %s/%s/%s %s: %w", entry.RegimeCode, entry.PersonType, entry.Category, key, err)
			}
		}
	}
	return nil
}

func rowsMatch(ctx context.Context, tx *sql.Tx, id string, data loader.Dataset, digest string, storedDigest sql.NullString) (bool, error) {
	if !storedDigest.Valid || storedDigest.String != digest {
		return false, nil
	}
	var docs, passages int
	if err := tx.QueryRowContext(ctx, "SELECT count(*) FROM corpus_documents WHERE corpus_version_id=$1", id).Scan(&docs); err != nil {
		return false, fmt.Errorf("count corpus documents: %w", err)
	}
	query := "SELECT count(*) FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1"
	if err := tx.QueryRowContext(ctx, query, id).Scan(&passages); err != nil {
		return false, fmt.Errorf("count corpus passages: %w", err)
	}
	var refsCount int
	if err := tx.QueryRowContext(ctx, "SELECT count(*) FROM rule_legal_refs WHERE corpus_version_id=$1", id).Scan(&refsCount); err != nil {
		return false, fmt.Errorf("count rule legal refs: %w", err)
	}
	expectedRefs := 0
	for _, entry := range data.RuleRefs {
		expectedRefs += len(entry.Keys)
	}
	if docs != len(data.Manifest.Documents) || passages != len(data.Passages) || refsCount != expectedRefs {
		return false, nil
	}
	for _, entry := range data.RuleRefs {
		for _, key := range entry.Keys {
			var found bool
			if err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM rule_legal_refs
				WHERE corpus_version_id=$1 AND regime_code=$2 AND person_type=$3 AND category_code=$4 AND passage_key=$5 AND confidence=$6)`,
				id, entry.RegimeCode, entry.PersonType, entry.Category, key, entry.Confidence).Scan(&found); err != nil {
				return false, fmt.Errorf("read rule legal ref %s: %w", key, err)
			}
			if !found {
				return false, nil
			}
		}
	}
	for _, expected := range data.Manifest.Documents {
		var code, publisher, dof, effective, url, hash string
		query := "SELECT code,publisher,dof_date::text,effective_from::text,official_url,source_sha256 FROM corpus_documents WHERE corpus_version_id=$1 AND code=$2"
		if err := tx.QueryRowContext(ctx, query, id, expected.Code).Scan(&code, &publisher, &dof, &effective, &url, &hash); err != nil {
			return false, fmt.Errorf("read corpus document %s: %w", expected.Code, err)
		}
		if publisher != expected.Publisher || dof != expected.DOFDate || effective != expected.EffectiveFrom || url != expected.OfficialURL || hash != expected.SHA256 {
			return false, nil
		}
	}
	for _, expected := range data.Passages {
		var reference, text, normalized, hash string
		var ordinal int
		query := "SELECT p.reference,p.ordinal,p.text,p.normalized_text,p.content_sha256 FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1 AND d.code=$2 AND p.passage_key=$3"
		if err := tx.QueryRowContext(ctx, query, id, expected.DocumentCode, expected.Key).Scan(&reference, &ordinal, &text, &normalized, &hash); err != nil {
			return false, fmt.Errorf("read corpus passage %s: %w", expected.Key, err)
		}
		if reference != expected.Reference || ordinal != expected.Ordinal || text != expected.Text || normalized != expected.NormalizedText || hash != expected.SHA256 {
			return false, nil
		}
	}
	return true, nil
}

// LifecycleOptions contains explicit options for an owner-only lifecycle step.
type LifecycleOptions struct {
	AllowLowConfidence bool
	ContentDigest      string
}

var cpaReferencePattern = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._:/# -]{0,199}$`)

var (
	errCPAReferenceInvalid         = errors.New("CPA reference must be 1-200 printable safe characters")
	errContentDigestInvalid        = errors.New("expected content digest must be 64 lowercase hexadecimal characters")
	errContentDigestMismatch       = errors.New("expected content digest does not match stored corpus content digest")
	errStoredContentDigestMismatch = errors.New("stored corpus content digest does not match database rows")
	errZeroRuleRefs                = errors.New("cannot approve corpus version with zero rule refs")
	errUnresolvedRuleRefs          = errors.New("cannot approve corpus version with unresolved rule refs")
	errLowConfidenceRuleRefs       = errors.New("cannot approve while rule refs contain low-confidence entries")
	errInvalidLifecycleState       = errors.New("invalid corpus lifecycle state")
	errUnknownLifecycleAction      = errors.New("unknown corpus lifecycle action")
)

// ValidateCPAReference checks the printable, bounded identifier supplied for CPA approval.
func ValidateCPAReference(reference string) error {
	if !cpaReferencePattern.MatchString(strings.TrimSpace(reference)) {
		return errCPAReferenceInvalid
	}
	return nil
}

// Lifecycle executes an owner-only approval, activation, or retirement step.
func Lifecycle(ctx context.Context, db *sql.DB, action, version, cpaReference string, options LifecycleOptions) error {
	if err := migrations.RequireOwner(ctx, db); err != nil {
		return fmt.Errorf("corpus lifecycle requires cc_owner connection: %w", err)
	}
	year, err := loader.ParseFiscalYear(version)
	if err != nil {
		return err
	}
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin lifecycle transaction: %w", err)
	}
	defer func() { _ = tx.Rollback() }()
	var id, status string
	if err := tx.QueryRowContext(ctx, "SELECT id,status FROM corpus_versions WHERE fiscal_year=$1 AND version=$2 FOR UPDATE", year, version).Scan(&id, &status); err != nil {
		return fmt.Errorf("find corpus version: %w", err)
	}
	switch action {
	case "approve":
		cpaReference = strings.TrimSpace(cpaReference)
		if err := ValidateCPAReference(cpaReference); err != nil {
			return err
		}
		if len(options.ContentDigest) != 64 || strings.Trim(options.ContentDigest, "0123456789abcdef") != "" {
			return errContentDigestInvalid
		}
		var storedDigest sql.NullString
		if err := tx.QueryRowContext(ctx, "SELECT content_digest FROM corpus_versions WHERE id=$1", id).Scan(&storedDigest); err != nil {
			return fmt.Errorf("read stored corpus content digest: %w", err)
		}
		if !storedDigest.Valid || storedDigest.String != options.ContentDigest {
			return errContentDigestMismatch
		}
		actualDigest, err := digestVersionRows(ctx, tx, id)
		if err != nil {
			return fmt.Errorf("recompute corpus content digest: %w", err)
		}
		if actualDigest != storedDigest.String {
			return errStoredContentDigestMismatch
		}
		entries, err := readRuleRefs(ctx, tx, id)
		if err != nil {
			return err
		}
		if countRuleRefs(entries) == 0 {
			return errZeroRuleRefs
		}
		unresolved, err := unresolvedRefs(ctx, tx, id, entries)
		if err != nil {
			return err
		}
		if len(unresolved) > 0 {
			return fmt.Errorf("%w: %s", errUnresolvedRuleRefs, strings.Join(unresolved, ", "))
		}
		lowConfidence, err := hasLowConfidenceRefs(ctx, tx, id)
		if err != nil {
			return err
		}
		if lowConfidence && !options.AllowLowConfidence {
			return fmt.Errorf("%w; pass -allow-low-confidence after CPA review", errLowConfidenceRuleRefs)
		}
		if status != "draft" {
			return fmt.Errorf("%w: cannot approve corpus version in %s status", errInvalidLifecycleState, status)
		}
		var approvalNote any
		if lowConfidence && options.AllowLowConfidence {
			approvalNote = "CPA approved low-confidence rule refs with explicit override"
		}
		if _, err := tx.ExecContext(ctx, "UPDATE corpus_versions SET status='approved',approved_at=now(),approved_by=$2,approval_note=$3 WHERE id=$1", id, cpaReference, approvalNote); err != nil {
			return fmt.Errorf("approve corpus version: %w", err)
		}
	case "activate":
		if status != "approved" {
			return fmt.Errorf("%w: cannot activate corpus version in %s status", errInvalidLifecycleState, status)
		}
		var activeID string
		err = tx.QueryRowContext(ctx, "SELECT id FROM corpus_versions WHERE fiscal_year=$1 AND status='active' FOR UPDATE", year).Scan(&activeID)
		if err != nil && !errors.Is(err, sql.ErrNoRows) {
			return fmt.Errorf("find active corpus version: %w", err)
		}
		if err == nil && activeID != id {
			if _, err := tx.ExecContext(ctx, "UPDATE corpus_versions SET status='retired' WHERE id=$1", activeID); err != nil {
				return fmt.Errorf("retire previous corpus version: %w", err)
			}
		}
		_, err = tx.ExecContext(ctx, "UPDATE corpus_versions SET status='active' WHERE id=$1", id)
	case "retire":
		if status != "active" {
			return fmt.Errorf("%w: cannot retire corpus version in %s status", errInvalidLifecycleState, status)
		}
		_, err = tx.ExecContext(ctx, "UPDATE corpus_versions SET status='retired' WHERE id=$1", id)
	default:
		return fmt.Errorf("%w %q", errUnknownLifecycleAction, action)
	}
	if err != nil {
		return fmt.Errorf("%s corpus version: %w", action, err)
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit corpus lifecycle: %w", err)
	}
	return nil
}

func digestVersionRows(ctx context.Context, q queryer, versionID string) (string, error) {
	var manifestDocuments []ingest.DocumentManifest
	docRows, err := q.QueryContext(ctx, `SELECT code,publisher,dof_date::text,effective_from::text,official_url,source_sha256,retrieved_at
		FROM corpus_documents WHERE corpus_version_id=$1 ORDER BY code`, versionID)
	if err != nil {
		return "", fmt.Errorf("query digest documents: %w", err)
	}
	for docRows.Next() {
		var doc ingest.DocumentManifest
		var retrievedAt time.Time
		if err := docRows.Scan(&doc.Code, &doc.Publisher, &doc.DOFDate, &doc.EffectiveFrom, &doc.OfficialURL, &doc.SHA256, &retrievedAt); err != nil {
			docRows.Close()
			return "", fmt.Errorf("scan digest document: %w", err)
		}
		doc.RetrievedAt = retrievedAt.UTC().Format(time.RFC3339Nano)
		manifestDocuments = append(manifestDocuments, doc)
	}
	if err := docRows.Err(); err != nil {
		docRows.Close()
		return "", fmt.Errorf("iterate digest documents: %w", err)
	}
	if err := docRows.Close(); err != nil {
		return "", fmt.Errorf("close digest documents: %w", err)
	}
	passageRows, err := q.QueryContext(ctx, `SELECT d.code,p.passage_key,p.reference,p.ordinal,p.text,p.normalized_text,p.content_sha256
		FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id
		WHERE d.corpus_version_id=$1 ORDER BY d.code,p.ordinal,p.passage_key`, versionID)
	if err != nil {
		return "", fmt.Errorf("query digest passages: %w", err)
	}
	var passages []loader.Passage
	for passageRows.Next() {
		var passage loader.Passage
		if err := passageRows.Scan(&passage.DocumentCode, &passage.Key, &passage.Reference, &passage.Ordinal, &passage.Text, &passage.NormalizedText, &passage.SHA256); err != nil {
			passageRows.Close()
			return "", fmt.Errorf("scan digest passage: %w", err)
		}
		passages = append(passages, passage)
	}
	if err := passageRows.Err(); err != nil {
		passageRows.Close()
		return "", fmt.Errorf("iterate digest passages: %w", err)
	}
	if err := passageRows.Close(); err != nil {
		return "", fmt.Errorf("close digest passages: %w", err)
	}
	refRows, err := q.QueryContext(ctx, `SELECT regime_code,person_type,category_code,passage_key,confidence
		FROM rule_legal_refs WHERE corpus_version_id=$1 ORDER BY regime_code,person_type,category_code,passage_key`, versionID)
	if err != nil {
		return "", fmt.Errorf("query digest refs: %w", err)
	}
	var entries []refs.Entry
	for refRows.Next() {
		var entry refs.Entry
		var key string
		if err := refRows.Scan(&entry.RegimeCode, &entry.PersonType, &entry.Category, &key, &entry.Confidence); err != nil {
			refRows.Close()
			return "", fmt.Errorf("scan digest ref: %w", err)
		}
		entry.Keys = []string{key}
		entries = append(entries, entry)
	}
	if err := refRows.Err(); err != nil {
		refRows.Close()
		return "", fmt.Errorf("iterate digest refs: %w", err)
	}
	if err := refRows.Close(); err != nil {
		return "", fmt.Errorf("close digest refs: %w", err)
	}
	return loader.CanonicalRowsDigest(manifestDocuments, passages, entries)
}

// CompareActive computes stable passage-key changes against the active version.
func CompareActive(ctx context.Context, db *sql.DB, data loader.Dataset) (loader.Diff, error) {
	if err := loader.ValidateDataset(data); err != nil {
		return loader.Diff{}, fmt.Errorf("validate corpus for comparison: %w", err)
	}
	year, err := loader.ParseFiscalYear(data.Manifest.Version)
	if err != nil {
		return loader.Diff{}, fmt.Errorf("parse corpus fiscal year: %w", err)
	}
	var activeID string
	query := "SELECT id FROM corpus_versions WHERE fiscal_year=$1 AND status='active'"
	if err := db.QueryRowContext(ctx, query, year).Scan(&activeID); errors.Is(err, sql.ErrNoRows) {
		diff := loader.ComparePassages(nil, data.Passages)
		diff.RefsAdded, diff.RefsRemoved = loader.CompareRuleRefs(nil, data.RuleRefs)
		return diff, nil
	} else if err != nil {
		return loader.Diff{}, fmt.Errorf("find active corpus version: %w", err)
	}
	oldRefs, err := readRuleRefs(ctx, db, activeID)
	if err != nil {
		return loader.Diff{}, err
	}
	query = "SELECT p.passage_key,p.reference,p.ordinal,p.content_sha256 FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1"
	rows, err := db.QueryContext(ctx, query, activeID)
	if err != nil {
		return loader.Diff{}, fmt.Errorf("read active corpus passages: %w", err)
	}
	defer rows.Close()
	old := []loader.Passage{}
	for rows.Next() {
		var passage loader.Passage
		if err := rows.Scan(&passage.Key, &passage.Reference, &passage.Ordinal, &passage.SHA256); err != nil {
			return loader.Diff{}, fmt.Errorf("scan active corpus passage: %w", err)
		}
		old = append(old, passage)
	}
	if err := rows.Err(); err != nil {
		return loader.Diff{}, fmt.Errorf("iterate active corpus passages: %w", err)
	}
	diff := loader.ComparePassages(old, data.Passages)
	diff.RefsAdded, diff.RefsRemoved = loader.CompareRuleRefs(oldRefs, data.RuleRefs)
	return diff, nil
}

type queryer interface {
	QueryContext(context.Context, string, ...any) (*sql.Rows, error)
	QueryRowContext(context.Context, string, ...any) *sql.Row
}

func readRuleRefs(ctx context.Context, db queryer, versionID string) ([]refs.Entry, error) {
	rows, err := db.QueryContext(ctx, `SELECT regime_code,person_type,category_code,passage_key,confidence
		FROM rule_legal_refs WHERE corpus_version_id=$1 ORDER BY regime_code,person_type,category_code,passage_key`, versionID)
	if err != nil {
		return nil, fmt.Errorf("read rule legal refs: %w", err)
	}
	defer rows.Close()
	entries := map[string]*refs.Entry{}
	var ordered []string
	for rows.Next() {
		var entry refs.Entry
		var key, confidence string
		if err := rows.Scan(&entry.RegimeCode, &entry.PersonType, &entry.Category, &key, &confidence); err != nil {
			return nil, fmt.Errorf("scan rule legal ref: %w", err)
		}
		id := entry.RegimeCode + "/" + entry.PersonType + "/" + entry.Category
		if entries[id] == nil {
			entry.Confidence, entry.Source, entry.BasisText = confidence, refs.SourceDescription, "stored catalog legal basis"
			entries[id] = &entry
			ordered = append(ordered, id)
		}
		entries[id].Keys = append(entries[id].Keys, key)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate rule legal refs: %w", err)
	}
	result := make([]refs.Entry, 0, len(ordered))
	for _, id := range ordered {
		result = append(result, *entries[id])
	}
	return result, nil
}

// VerifyRefs returns rule references that do not resolve within the requested corpus version.
func VerifyRefs(ctx context.Context, db *sql.DB, version string) ([]string, error) {
	year, err := loader.ParseFiscalYear(version)
	if err != nil {
		return nil, err
	}
	var versionID string
	if err := db.QueryRowContext(ctx, "SELECT id FROM corpus_versions WHERE fiscal_year=$1 AND version=$2", year, version).Scan(&versionID); err != nil {
		return nil, fmt.Errorf("find corpus version %s: %w", version, err)
	}
	entries, err := readRuleRefs(ctx, db, versionID)
	if err != nil {
		return nil, err
	}
	if countRuleRefs(entries) == 0 {
		return nil, errors.New("corpus version has zero rule refs")
	}
	return unresolvedRefs(ctx, db, versionID, entries)
}

func countRuleRefs(entries []refs.Entry) int {
	count := 0
	for _, entry := range entries {
		count += len(entry.Keys)
	}
	return count
}

func unresolvedRefs(ctx context.Context, db queryer, versionID string, entries []refs.Entry) ([]string, error) {
	rows, err := db.QueryContext(ctx, `SELECT p.passage_key FROM corpus_passages p
		JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1`, versionID)
	if err != nil {
		return nil, fmt.Errorf("read passage keys: %w", err)
	}
	defer rows.Close()
	passageKeys := []string{}
	for rows.Next() {
		var key string
		if err := rows.Scan(&key); err != nil {
			return nil, fmt.Errorf("scan passage key: %w", err)
		}
		passageKeys = append(passageKeys, key)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate passage keys: %w", err)
	}
	var unresolved []string
	for _, entry := range entries {
		for _, key := range entry.Keys {
			if !refs.Resolves(key, passageKeys) {
				unresolved = append(unresolved, entry.RegimeCode+"/"+entry.PersonType+"/"+entry.Category+" "+key)
			}
		}
	}
	return unresolved, nil
}

func hasLowConfidenceRefs(ctx context.Context, db queryer, versionID string) (bool, error) {
	var low bool
	err := db.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM rule_legal_refs
		WHERE corpus_version_id=$1 AND confidence='low')`, versionID).Scan(&low)
	if err != nil {
		return false, fmt.Errorf("check stored rule-ref confidence: %w", err)
	}
	return low, nil
}
