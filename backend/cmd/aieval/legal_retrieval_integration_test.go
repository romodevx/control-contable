//go:build integration

package main

import (
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"os"
	"testing"

	"github.com/stretchr/testify/require"

	legaldomain "github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	legalpostgres "github.com/romodevx/control-contable/backend/internal/legalcorpus/infra/postgres"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

func TestMain(m *testing.M) {
	os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up)))
}

func TestEvaluateRetrievalAgainstActiveCorpusOnly(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	seedCorpusVersion(t, owner, 2027, "2027.0", "active", map[string]string{
		"LISR:27:I":  "deducción estrictamente indispensable para la actividad",
		"LIVA:5:I":   "acreditamiento del impuesto al valor agregado estrictamente indispensable",
		"CFF:29":     "comprobante fiscal digital por internet",
		"RMF:3.3.1":  "regla miscelánea sobre maquinaria agrícola",
		"LISR:28:XX": "gastos no deducibles de ningún tipo",
	})
	// The draft and retired versions hold matching text under keys that must never surface.
	seedCorpusVersion(t, owner, 2027, "2027.1", "draft", map[string]string{
		"DRAFT:1": "deducción estrictamente indispensable comprobante maquinaria",
	})
	seedCorpusVersion(t, owner, 2026, "2026.0", "retired", map[string]string{
		"RETIRED:1": "deducción estrictamente indispensable comprobante maquinaria",
	})

	txm, err := pgdb.NewTxManager(db.Connect(t, pgtest.RoleApp))
	require.NoError(t, err)
	repo, err := legalpostgres.NewRepository(legaldomain.MaxSearchResults)
	require.NoError(t, err)

	cases := []retrievalCase{
		{ID: "r1", Query: "deducción estrictamente indispensable", ExpectedKeys: []string{"LISR:27:I", "LIVA:5:I"}},
		{ID: "r2", Query: "comprobante fiscal", ExpectedKeys: []string{"CFF:29"}},
		{ID: "r3", Query: "maquinaria agrícola", ExpectedKeys: []string{"RMF:3.3.1", "LISR:27:II"}, FiscalYear: 2027},
	}
	result, err := evaluateRetrieval(t.Context(), txm, repo, cases, 2027, fixedNow)
	require.NoError(t, err)
	require.Equal(t, 4, result.found, "LISR:27:II is not in the corpus, so 4 of 5 keys are found")
	require.Equal(t, 5, result.expected)
	require.Equal(t, "2027.0", result.corpusVersion)
	for _, keys := range result.retrieved {
		require.NotContains(t, keys, "DRAFT:1")
		require.NotContains(t, keys, "RETIRED:1")
	}

	_, err = evaluateRetrieval(t.Context(), txm, repo, []retrievalCase{{ID: "r4", Query: "deducción", ExpectedKeys: []string{"RETIRED:1"}, FiscalYear: 2026}}, 2027, fixedNow)
	require.Error(t, err, "a retired-only fiscal year has no active corpus to evaluate")
}

func seedCorpusVersion(t *testing.T, db *sql.DB, year int, version, status string, passages map[string]string) {
	t.Helper()
	var versionID, documentID string
	require.NoError(t, db.QueryRowContext(t.Context(), `
		INSERT INTO corpus_versions (fiscal_year, version) VALUES ($1, $2) RETURNING id`, year, version).Scan(&versionID))
	require.NoError(t, db.QueryRowContext(t.Context(), `
		INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at)
		VALUES ($1, 'LISR', 'DOF', DATE '2026-01-01', DATE '2026-01-01', 'https://www.diputados.gob.mx/LISR', repeat('a', 64), now())
		RETURNING id`, versionID).Scan(&documentID))
	ordinal := 0
	for key, text := range passages {
		ordinal++
		hash := sha256.Sum256([]byte(text))
		_, err := db.ExecContext(t.Context(), `
			INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256)
			VALUES ($1, $2, $2, $3, $4, $5, $6)`,
			documentID, key, ordinal, text, legaldomain.NormalizeText(text), hex.EncodeToString(hash[:]))
		require.NoError(t, err)
	}
	if status == "draft" {
		return
	}
	_, err := db.ExecContext(t.Context(), `UPDATE corpus_versions SET status = 'approved', approved_at = now(), approved_by = 'integration-test-cpa', content_digest = repeat('a', 64) WHERE id = $1`, versionID)
	require.NoError(t, err)
	_, err = db.ExecContext(t.Context(), `UPDATE corpus_versions SET status = 'active' WHERE id = $1`, versionID)
	require.NoError(t, err)
	if status == "retired" {
		_, err = db.ExecContext(t.Context(), `UPDATE corpus_versions SET status = 'retired' WHERE id = $1`, versionID)
		require.NoError(t, err)
	}
}
