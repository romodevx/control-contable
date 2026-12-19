//go:build integration

package migrations_test

import (
	"database/sql"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

const legalCorpusVersion = 20261219100000

var legalCorpusTables = []string{"corpus_versions", "corpus_documents", "corpus_passages", "rule_legal_refs"}

func TestLegalCorpus_GrantsAndRLS(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	owner := db.Connect(t, pgtest.RoleOwner)
	for _, table := range legalCorpusTables {
		t.Run(table, func(t *testing.T) {
			var selectOK, insertOK, updateOK, deleteOK bool
			require.NoError(t, owner.QueryRowContext(t.Context(), `
				SELECT has_table_privilege('cc_app', $1, 'SELECT'), has_table_privilege('cc_app', $1, 'INSERT'),
				       has_table_privilege('cc_app', $1, 'UPDATE'), has_table_privilege('cc_app', $1, 'DELETE')`, table).
				Scan(&selectOK, &insertOK, &updateOK, &deleteOK))
			assert.True(t, selectOK)
			assert.False(t, insertOK)
			assert.False(t, updateOK)
			assert.False(t, deleteOK)
			var enabled, forced bool
			require.NoError(t, owner.QueryRowContext(t.Context(), `
				SELECT relrowsecurity, relforcerowsecurity FROM pg_class WHERE oid = $1::regclass`, table).
				Scan(&enabled, &forced))
			assert.True(t, enabled, "repo convention requires ENABLE RLS")
			assert.True(t, forced, "repo convention requires FORCE RLS")
			var loaderInsert, loaderUpdate, loaderDelete bool
			require.NoError(t, owner.QueryRowContext(t.Context(), `
			SELECT has_table_privilege('cc_legal_loader', $1, 'INSERT'), has_table_privilege('cc_legal_loader', $1, 'UPDATE'),
			       has_table_privilege('cc_legal_loader', $1, 'DELETE')`, table).
				Scan(&loaderInsert, &loaderUpdate, &loaderDelete))
			assert.True(t, loaderInsert)
			assert.True(t, loaderUpdate)
			assert.True(t, loaderDelete)
		})
	}
	_, err := app.ExecContext(t.Context(), "SELECT id FROM corpus_versions")
	require.NoError(t, err)
	_, err = app.ExecContext(t.Context(), "INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2099.0', 'draft')")
	require.Error(t, err, "cc_app is read only")

	// The owner connection is the only role able to SET the non-login loader role.
	err = execAsLegalLoader(t, owner, "INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2099.0', 'draft')")
	require.NoError(t, err, "loader can write corpus")
	err = execAsLegalLoader(t, owner, "SELECT id FROM taxpayers LIMIT 1")
	require.Error(t, err, "loader cannot read user data")
	err = execAsLegalLoader(t, owner, "UPDATE taxpayers SET display_name = display_name")
	require.Error(t, err, "loader cannot write user data")
}

func execAsLegalLoader(t *testing.T, owner *sql.DB, query string) error {
	t.Helper()
	tx, err := owner.BeginTx(t.Context(), nil)
	if err != nil {
		return err
	}
	defer func() { assert.NoError(t, tx.Rollback()) }()
	if _, err := tx.ExecContext(t.Context(), "SET LOCAL ROLE cc_legal_loader"); err != nil {
		return err
	}
	_, err = tx.ExecContext(t.Context(), query)
	return err
}

func TestLegalCorpus_ConstraintsAndFTS(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	_, err := owner.ExecContext(t.Context(), `INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2099.0', 'draft')`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2098, '2098.0', 'unknown')`)
	require.Error(t, err, "invalid lifecycle status must be rejected")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at) VALUES ((SELECT id FROM corpus_versions WHERE version='2099.0'), 'LISR', 'DOF', '2098-12-31', '2099-01-01', 'http://dof.gob.mx/x', repeat('a',64), now())`)
	require.Error(t, err, "non-HTTPS URLs must be rejected")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at) VALUES ((SELECT id FROM corpus_versions WHERE version='2099.0'), 'LISR', 'DOF', '2098-12-31', '2099-01-01', 'https://dof.gob.mx/x', repeat('a',64), now())`)
	require.NoError(t, err)
	docID := `(SELECT id FROM corpus_documents WHERE code='LISR')`
	insert := `INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256) VALUES (` + docID + `, 'LISR:27:I', 'Artículo 27, fracción I', 1, 'deducción estrictamente indispensable', 'deduccion estrictamente indispensable', repeat('b',64))`
	_, err = owner.ExecContext(t.Context(), insert)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), insert)
	require.Error(t, err, "duplicate passage key must be rejected")
	tx, err := owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { assert.NoError(t, tx.Rollback()) }()
	_, err = tx.ExecContext(t.Context(), `SET LOCAL enable_seqscan=off`)
	require.NoError(t, err)
	rows, err := tx.QueryContext(t.Context(), `EXPLAIN SELECT id FROM corpus_passages WHERE search_vector @@ plainto_tsquery('spanish', 'deduccion indispensable')`)
	require.NoError(t, err)
	defer rows.Close()
	var plan strings.Builder
	for rows.Next() {
		var line string
		require.NoError(t, rows.Scan(&line))
		plan.WriteString(line)
	}
	require.NoError(t, rows.Err())
	assert.True(t, strings.Contains(strings.ToLower(plan.String()), "gin"), plan.String())
}

func TestLegalCorpusMigration_DownToPreviousAndUp(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	p, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	_, err = p.DownTo(t.Context(), legalCorpusVersion-1)
	require.NoError(t, err)
	for _, table := range legalCorpusTables {
		var exists bool
		require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT to_regclass('public.' || $1) IS NOT NULL`, table).Scan(&exists))
		assert.False(t, exists, table)
	}
	require.NoError(t, migrations.Up(t.Context(), owner))
	for _, table := range legalCorpusTables {
		var exists bool
		require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT to_regclass('public.' || $1) IS NOT NULL`, table).Scan(&exists))
		assert.True(t, exists, table)
	}
}
