//go:build integration

package postgres

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"fmt"
	"os"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

const searchUser = "0199d4a2-0000-7000-8000-00000000e914"

func TestMain(m *testing.M) {
	os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up)))
}

func TestSearch_ranksAndOnlyReadsActiveVersions(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	seedVersion(t, owner, 2027, "2027.0", "active", []seedPassage{
		{key: "LISR:27:I", text: "deducción estrictamente indispensable para la actividad"},
		{key: "LISR:27:II", text: "deducción de inversiones y maquinaria"},
	})
	seedVersion(t, owner, 2028, "2028.0", "draft", []seedPassage{
		{key: "LISR:27:I", text: "deducción estrictamente indispensable para la actividad"},
	})
	seedVersion(t, owner, 2026, "2026.0", "retired", []seedPassage{
		{key: "LISR:27:I", text: "deducción estrictamente indispensable para la actividad"},
	})

	results := search(t, db, "deducción indispensable", domain.SearchFilter{FiscalYear: 2027}, 8)
	require.Len(t, results, 2)
	assert.Equal(t, "LISR:27:I", results[0].PassageKey)
	assert.Equal(t, "https://www.diputados.gob.mx/LISR", results[0].OfficialURL)
	assert.Equal(t, "2027.0", results[0].Version)

	for _, year := range []int{2026, 2028} {
		assert.Empty(t, search(t, db, "deducción indispensable", domain.SearchFilter{FiscalYear: year}, 8), "fiscal year %d", year)
	}
}

func TestLookupByKeyOnlyReadsActiveVersion(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	seedVersion(t, owner, 2027, "2027.0", "active", []seedPassage{{key: "LISR:27:I", text: "Ser estrictamente indispensable."}})
	seedVersion(t, owner, 2028, "2028.0", "draft", []seedPassage{{key: "LISR:27:I", text: "Texto borrador."}})
	seedVersion(t, owner, 2026, "2026.0", "retired", []seedPassage{{key: "LISR:27:I", text: "Texto retirado."}})
	active, found := lookupByKey(t, db, 2027, "LISR:27:I")
	require.True(t, found)
	require.Equal(t, "Ser estrictamente indispensable.", active.Text)
	for _, year := range []int{2028, 2026} {
		_, found := lookupByKey(t, db, year, "LISR:27:I")
		require.False(t, found, "fiscal year %d must not expose draft or retired passages", year)
	}
}

func TestActiveVersionExcludesDraftAndRetiredReleases(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	seedVersion(t, owner, 2027, "2027.0", "active", nil)
	seedVersion(t, owner, 2028, "2028.0", "draft", nil)
	seedVersion(t, owner, 2026, "2026.0", "retired", nil)
	txm, err := pgdb.NewTxManager(db.Connect(t, pgtest.RoleApp))
	require.NoError(t, err)
	var activeVersion string
	var active bool
	repo, err := NewRepository(domain.MaxSearchResults)
	require.NoError(t, err)
	for _, year := range []int{2026, 2027, 2028} {
		require.NoError(t, txm.ReadOnly(t.Context(), searchUser, func(ctx context.Context) error {
			var lookupErr error
			activeVersion, active, lookupErr = repo.ActiveVersion(ctx, year)
			return lookupErr
		}))
		if year == 2027 {
			assert.True(t, active)
			assert.Equal(t, "2027.0", activeVersion)
			continue
		}
		assert.False(t, active, "year %d must exclude non-active releases", year)
		assert.Empty(t, activeVersion)
	}
}

func TestLookupByKeyChoosesDeterministicDocumentForDuplicateKey(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	versionID := seedVersion(t, owner, 2027, "2027.0", "draft", nil)
	firstDocument := seedDocumentWithCode(t, owner, versionID, "LISR")
	secondDocument := seedDocumentWithCode(t, owner, versionID, "RLISR")
	documentIDs := []string{firstDocument, secondDocument}
	sort.Strings(documentIDs)
	textsByDocument := map[string]string{firstDocument: "first document", secondDocument: "second document"}
	for documentID, text := range textsByDocument {
		hash := sha256.Sum256([]byte(text))
		_, err := owner.ExecContext(t.Context(), `INSERT INTO corpus_passages
			(document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256)
			VALUES ($1,'LISR:27:I','Artículo 27',1,$2,$3,$4)`, documentID, text, domain.NormalizeText(text), hex.EncodeToString(hash[:]))
		require.NoError(t, err)
	}
	activateVersion(t, owner, versionID)

	got, found := lookupByKey(t, db, 2027, "LISR:27:I")
	require.True(t, found)
	require.Equal(t, textsByDocument[documentIDs[0]], got.Text)
}

func TestSearch_normalizesAccentsAndHandlesEmptyOrStopwordQueries(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedVersion(t, db.Connect(t, pgtest.RoleOwner), 2027, "2027.0", "active", []seedPassage{
		{key: "LISR:27:I", text: "deducción estrictamente indispensable"},
	})

	assert.Equal(t, "LISR:27:I", search(t, db, "deduccion", domain.SearchFilter{FiscalYear: 2027}, 8)[0].PassageKey)
	assert.Empty(t, search(t, db, "   ", domain.SearchFilter{FiscalYear: 2027}, 8))
	assert.Empty(t, search(t, db, "de la y", domain.SearchFilter{FiscalYear: 2027}, 8))
}

func TestSearch_treatsInjectionLookingQueryAsSearchText(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedVersion(t, db.Connect(t, pgtest.RoleOwner), 2027, "2027.0", "active", []seedPassage{
		{key: "LISR:27:I", text: "deducción estrictamente indispensable"},
	})

	results := search(t, db, "' OR 1=1; DROP TABLE corpus_passages; --", domain.SearchFilter{FiscalYear: 2027}, 8)
	assert.Empty(t, results)
	var tableExists bool
	require.NoError(t, db.Connect(t, pgtest.RoleApp).QueryRowContext(t.Context(), `
		SELECT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'corpus_passages')`).Scan(&tableExists))
	assert.True(t, tableExists)
}

func TestSearch_usesGINIndexOnRealisticCorpus(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	versionID := seedVersion(t, owner, 2027, "2027.0", "draft", nil)
	documentID := seedDocument(t, owner, versionID)
	_, err := owner.ExecContext(t.Context(), `
		INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256)
		SELECT $1, 'LISR:' || n::text, 'Artículo ' || n::text, n,
			CASE WHEN n = 20000 THEN 'deducción de maquinaria agrícola' ELSE 'texto legal general del contribuyente' END,
			CASE WHEN n = 20000 THEN 'deduccion de maquinaria agricola' ELSE 'texto legal general del contribuyente' END,
			encode(sha256(convert_to(CASE WHEN n = 20000 THEN 'deducción de maquinaria agrícola' ELSE 'texto legal general del contribuyente' END, 'UTF8')), 'hex')
		FROM generate_series(1, 20000) n`, documentID)
	require.NoError(t, err)
	activateVersion(t, owner, versionID)
	_, err = owner.ExecContext(t.Context(), `ANALYZE corpus_versions, corpus_documents, corpus_passages`)
	require.NoError(t, err)

	dbtx, err := pgdb.NewTxManager(db.Connect(t, pgtest.RoleApp))
	require.NoError(t, err)
	repo, err := NewRepository(domain.MaxSearchResults)
	require.NoError(t, err)
	var plan string
	require.NoError(t, dbtx.ReadOnly(t.Context(), searchUser, func(ctx context.Context) error {
		gormDB, err := pgdb.Conn(ctx)
		if err != nil {
			return err
		}
		// A deterministic plan-shape check (MODULE-legalcorpus §9: CI avoids wall-clock
		// thresholds): on this small, uniform table a sequential scan is the planner's
		// rational choice, so seqscan is disabled to prove the statement can be driven
		// by the GIN index. Real latency is the release k6 protocol on the v1 corpus.
		if err := gormDB.Exec("SET LOCAL enable_seqscan = off").Error; err != nil {
			return err
		}
		sqlQuery, args := buildSearchQuery("maquinaria", domain.SearchFilter{FiscalYear: 2027}, 8)
		rows, err := gormDB.Raw("EXPLAIN (ANALYZE, BUFFERS) "+sqlQuery, args...).Rows()
		if err != nil {
			return err
		}
		defer rows.Close()
		var lines []string
		for rows.Next() {
			var line string
			if err := rows.Scan(&line); err != nil {
				return err
			}
			lines = append(lines, line)
		}
		plan = strings.Join(lines, "\n")
		return rows.Err()
	}))
	t.Logf("EXPLAIN (ANALYZE, BUFFERS):\n%s", plan)
	assert.Contains(t, plan, "Bitmap Index Scan on corpus_passages_search_vector_gin", plan)

	// Keep the adapter construction in this test tied to the public search port.
	assert.Implements(t, (*domain.PassageSearch)(nil), repo)
}

func TestSearch_p95AtTwentyVirtualUsers(t *testing.T) {
	if testing.Short() {
		t.Skip("legal corpus latency protocol is excluded from short tests")
	}
	documents := requiredPositiveEnv(t, "LEGALCORPUS_PERF_DOCUMENTS")
	passages := requiredPositiveEnv(t, "LEGALCORPUS_PERF_PASSAGES")
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	seedPerformanceCorpus(t, owner, documents, passages)
	dbtx, err := pgdb.NewTxManager(db.Connect(t, pgtest.RoleApp))
	require.NoError(t, err)
	repo, err := NewRepository(domain.MaxSearchResults)
	require.NoError(t, err)
	queries := []string{"deducción indispensable", "maquinaria agrícola", "impuesto al valor agregado", "pagos provisionales"}

	// The protocol is one minute of warm-up followed by five minutes with 20 VUs.
	warmupEnd := time.Now().Add(time.Minute)
	if _, err := runSearchLoad(t, dbtx, repo, queries, warmupEnd, false); err != nil {
		t.Fatal(err)
	}
	latencies, err := runSearchLoad(t, dbtx, repo, queries, time.Now().Add(5*time.Minute), true)
	require.NoError(t, err)
	require.GreaterOrEqual(t, len(latencies), 1000)
	sort.Slice(latencies, func(i, j int) bool { return latencies[i] < latencies[j] })
	p50 := latencies[(len(latencies)*50+99)/100-1]
	p95 := latencies[(len(latencies)*95+99)/100-1]
	p99 := latencies[(len(latencies)*99+99)/100-1]
	seed := sha256.Sum256([]byte(fmt.Sprintf("legalcorpus-perf-v1:%d:%d", documents, passages)))
	t.Logf("corpus_version=2027.0 documents=%d passages=%d postgres=18 indexes=corpus_passages_search_vector_gin hardware_cpu=%d cache=warm seed_manifest_sha256=%s queries=%d p50=%s p95=%s p99=%s errors=0", documents, passages, runtime.NumCPU(), hex.EncodeToString(seed[:]), len(latencies), p50, p95, p99)
	assert.LessOrEqual(t, p95, 50*time.Millisecond)
}

func runSearchLoad(t *testing.T, txm *pgdb.TxManager, repo domain.PassageSearch, queries []string, until time.Time, collect bool) ([]time.Duration, error) {
	t.Helper()
	var latencies []time.Duration
	var latencyMu sync.Mutex
	var workerGroup sync.WaitGroup
	for worker := range 20 {
		workerGroup.Add(1)
		go func(worker int) {
			defer workerGroup.Done()
			for i := 0; time.Now().Before(until); i++ {
				query := queries[(worker+i)%len(queries)]
				started := time.Now()
				err := txm.ReadOnly(t.Context(), searchUser, func(ctx context.Context) error {
					_, err := repo.Search(ctx, query, domain.SearchFilter{FiscalYear: 2027}, domain.MaxSearchResults)
					return err
				})
				if err != nil {
					latencyMu.Lock()
					latencies = append(latencies, time.Duration(-1))
					latencyMu.Unlock()
					continue
				}
				if collect {
					latencyMu.Lock()
					latencies = append(latencies, time.Since(started))
					latencyMu.Unlock()
				}
			}
		}(worker)
	}
	workerGroup.Wait()
	for _, latency := range latencies {
		if latency < 0 {
			return latencies, fmt.Errorf("legal corpus load query failed")
		}
	}
	return latencies, nil
}

func requiredPositiveEnv(t *testing.T, key string) int {
	t.Helper()
	raw := os.Getenv(key)
	if raw == "" {
		t.Skipf("set %s to the exact approved v1 corpus count to run the release latency protocol", key)
	}
	value, err := strconv.Atoi(raw)
	require.NoError(t, err)
	require.Positive(t, value)
	return value
}

func seedPerformanceCorpus(t *testing.T, db *sql.DB, documentCount, passageCount int) {
	t.Helper()
	versionID := seedVersion(t, db, 2027, "2027.0", "draft", nil)
	_, err := db.ExecContext(t.Context(), `
		INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at)
		SELECT $1, 'DOC' || lpad(n::text, 10, '0'), 'DOF', DATE '2026-01-01', DATE '2026-01-01',
			'https://www.diputados.gob.mx/LISR', repeat('a', 64), now()
		FROM generate_series(1, $2) n`, versionID, documentCount)
	require.NoError(t, err)
	_, err = db.ExecContext(t.Context(), `
		INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256)
		SELECT d.id, 'PERF:' || n::text, 'Artículo ' || n::text, n,
			CASE WHEN n % 4 = 0 THEN 'deducción estrictamente indispensable maquinaria agrícola'
				ELSE 'texto legal general sobre contribuyente impuesto declaración actividad' END,
			CASE WHEN n % 4 = 0 THEN 'deduccion estrictamente indispensable maquinaria agricola'
			ELSE 'texto legal general sobre contribuyente impuesto pago actividad' END,
			encode(sha256(convert_to(CASE WHEN n % 4 = 0 THEN 'deducción estrictamente indispensable maquinaria agrícola'
				ELSE 'texto legal general sobre contribuyente impuesto declaración actividad' END, 'UTF8')), 'hex')
		FROM generate_series(1, $2) n
		JOIN corpus_documents d ON d.corpus_version_id = $1
			AND d.code = 'DOC' || lpad((((n - 1) % $3) + 1)::text, 10, '0')`, versionID, passageCount, documentCount)
	require.NoError(t, err)
	activateVersion(t, db, versionID)
}

type seedPassage struct {
	key  string
	text string
}

func seedVersion(t *testing.T, db *sql.DB, year int, version, status string, passages []seedPassage) string {
	t.Helper()
	var id string
	require.NoError(t, db.QueryRowContext(t.Context(), `
		INSERT INTO corpus_versions (fiscal_year, version) VALUES ($1, $2) RETURNING id`, year, version).Scan(&id))
	if len(passages) > 0 {
		documentID := seedDocument(t, db, id)
		for i, passage := range passages {
			hash := sha256.Sum256([]byte(passage.text))
			_, err := db.ExecContext(t.Context(), `
				INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256)
				VALUES ($1, $2, $3, $4, $5, $6, $7)`,
				documentID, passage.key, strings.ReplaceAll(passage.key, ":", " "), i+1, passage.text, domain.NormalizeText(passage.text), hex.EncodeToString(hash[:]))
			require.NoError(t, err)
		}
	}
	if status != "draft" {
		activateVersion(t, db, id)
	}
	if status == "retired" {
		_, err := db.ExecContext(t.Context(), `UPDATE corpus_versions SET status = 'retired' WHERE id = $1`, id)
		require.NoError(t, err)
	}
	return id
}

func seedDocument(t *testing.T, db *sql.DB, versionID string) string {
	t.Helper()
	return seedDocumentWithCode(t, db, versionID, "LISR")
}

// seedDocumentWithCode inserts one document of a version; codes are unique
// per version (corpus_documents_version_code_key).
func seedDocumentWithCode(t *testing.T, db *sql.DB, versionID, code string) string {
	t.Helper()
	var id string
	require.NoError(t, db.QueryRowContext(t.Context(), `
		INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at)
		VALUES ($1, $2, 'DOF', DATE '2026-01-01', DATE '2026-01-01', 'https://www.diputados.gob.mx/LISR', repeat('a', 64), now())
		RETURNING id`, versionID, code).Scan(&id))
	return id
}

func activateVersion(t *testing.T, db *sql.DB, id string) {
	t.Helper()
	_, err := db.ExecContext(t.Context(), `UPDATE corpus_versions SET status = 'approved', approved_at = now(), approved_by = 'integration-test-cpa',content_digest=repeat('a',64) WHERE id = $1`, id)
	require.NoError(t, err)
	_, err = db.ExecContext(t.Context(), `UPDATE corpus_versions SET status = 'active' WHERE id = $1`, id)
	require.NoError(t, err)
}

// lookupByKey reads one passage as cc_app inside a read-only transaction,
// the way the advice use case does.
func lookupByKey(t *testing.T, db *pgtest.Database, year int, key string) (domain.Passage, bool) {
	t.Helper()
	txm, err := pgdb.NewTxManager(db.Connect(t, pgtest.RoleApp))
	require.NoError(t, err)
	repo, err := NewRepository(domain.MaxSearchResults)
	require.NoError(t, err)
	var (
		passage domain.Passage
		found   bool
	)
	require.NoError(t, txm.ReadOnly(t.Context(), searchUser, func(ctx context.Context) error {
		passage, found, err = repo.LookupByKey(ctx, year, key)
		return err
	}))
	return passage, found
}

func search(t *testing.T, db *pgtest.Database, query string, filter domain.SearchFilter, limit int) []domain.Passage {
	t.Helper()
	txm, err := pgdb.NewTxManager(db.Connect(t, pgtest.RoleApp))
	require.NoError(t, err)
	repo, err := NewRepository(domain.MaxSearchResults)
	require.NoError(t, err)
	var results []domain.Passage
	require.NoError(t, txm.ReadOnly(t.Context(), searchUser, func(ctx context.Context) error {
		results, err = repo.Search(ctx, query, filter, limit)
		return err
	}))
	return results
}
