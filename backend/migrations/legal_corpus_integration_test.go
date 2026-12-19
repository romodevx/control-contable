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
			// Approval and activation are cc_owner steps: the loader has no table-wide
			// UPDATE on versions (only updated_at, for the triggers' row lock).
			assert.Equal(t, table == "corpus_documents", loaderUpdate,
				"only document UPDATE remains for the passage draft trigger's row lock")
			if table == "corpus_versions" {
				var statusUpdate, approvedUpdate, lockUpdate bool
				require.NoError(t, owner.QueryRowContext(t.Context(), `
					SELECT has_column_privilege('cc_legal_loader', 'corpus_versions', 'status', 'UPDATE'),
					       has_column_privilege('cc_legal_loader', 'corpus_versions', 'approved_by', 'UPDATE'),
					       has_column_privilege('cc_legal_loader', 'corpus_versions', 'updated_at', 'UPDATE')`).
					Scan(&statusUpdate, &approvedUpdate, &lockUpdate))
				assert.False(t, statusUpdate, "loader cannot change status")
				assert.False(t, approvedUpdate, "loader cannot write approval metadata")
				assert.True(t, lockUpdate, "loader needs updated_at column UPDATE to SELECT FOR UPDATE the version")
			}
			assert.Equal(t, table == "rule_legal_refs", loaderDelete,
				"loader DELETE is retained only for idempotently replaced draft refs")
			for _, role := range []string{"cc_worker", "cc_webhook", "public"} {
				var hasAny bool
				require.NoError(t, owner.QueryRowContext(t.Context(), `
					SELECT has_table_privilege($1, $2, 'SELECT,INSERT,UPDATE,DELETE')`, role, table).Scan(&hasAny))
				assert.False(t, hasAny, "%s must have no access to %s", role, table)
			}
		})
	}
	_, err := app.ExecContext(t.Context(), "SELECT id FROM corpus_versions")
	require.NoError(t, err)
	_, err = app.ExecContext(t.Context(), "INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2099.0', 'draft')")
	require.Error(t, err, "cc_app is read only")

	// Exercise each loader table through FORCE RLS with the actual loader role.
	err = execAsLegalLoader(t, owner, `
		INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2099.0', 'draft');
		INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at)
		VALUES ((SELECT id FROM corpus_versions WHERE version='2099.0'), 'LISR', 'DOF', '2098-12-31', '2099-01-01', 'https://dof.gob.mx/x', repeat('a',64), now());
		INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256)
		VALUES ((SELECT id FROM corpus_documents WHERE code='LISR'), 'LISR:27:I', 'Artículo 27, fracción I', 1, 'deducción estrictamente indispensable', 'deduccion estrictamente indispensable', encode(sha256(convert_to('deducción estrictamente indispensable','UTF8')),'hex'));
		INSERT INTO rule_legal_refs (corpus_version_id,regime_code, person_type, category_code, passage_key,confidence)
		VALUES ((SELECT id FROM corpus_versions WHERE version='2099.0'), '612', 'fisica', 'software', 'LISR:27:I','low');`)
	require.NoError(t, err, "loader can insert corpus rows through FORCE RLS")
	// execAsLegalLoader rolls back, so commit one draft ref as the owner to prove cc_app reads it.
	_, err = owner.ExecContext(t.Context(), `
		INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2098, '2098.0', 'draft');
		INSERT INTO rule_legal_refs (corpus_version_id, regime_code, person_type, category_code, passage_key)
		SELECT id, '612', 'fisica', 'software', 'LISR:27' FROM corpus_versions WHERE version = '2098.0';
		UPDATE corpus_versions SET status='approved',approved_at=now(),approved_by='CPA-test',content_digest=repeat('a',64) WHERE version='2098.0';
		UPDATE corpus_versions SET status='active' WHERE version='2098.0';`)
	require.NoError(t, err)
	var appRefCount int
	require.NoError(t, app.QueryRowContext(t.Context(), "SELECT count(*) FROM rule_legal_refs").Scan(&appRefCount), "cc_app can read rule refs")
	assert.Equal(t, 1, appRefCount, "cc_app can read approved rule refs but not drafts")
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
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2098.1', 'draft')`)
	require.Error(t, err, "version year must match fiscal year")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at) VALUES ((SELECT id FROM corpus_versions WHERE version='2099.0'), 'LISR', 'DOF', '2098-12-31', '2099-01-01', 'http://dof.gob.mx/x', repeat('a',64), now())`)
	require.Error(t, err, "non-HTTPS URLs must be rejected")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at) VALUES ((SELECT id FROM corpus_versions WHERE version='2099.0'), 'LISR', 'DOF', '2098-12-31', '2099-01-01', 'https://dof.gob.mx/x', repeat('a',64), now())`)
	require.NoError(t, err)
	docID := `(SELECT id FROM corpus_documents WHERE code='LISR')`
	insert := `INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256) VALUES (` + docID + `, 'LISR:27:I', 'Artículo 27, fracción I', 1, 'deducción estrictamente indispensable', 'deduccion estrictamente indispensable', encode(sha256(convert_to('deducción estrictamente indispensable','UTF8')),'hex'))`
	_, err = owner.ExecContext(t.Context(), insert)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), insert)
	require.Error(t, err, "duplicate passage key must be rejected")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256) VALUES (`+docID+`, 'bad key', 'Artículo inválido', 2, 'texto', 'texto', repeat('b',64))`)
	require.Error(t, err, "malformed passage key must be rejected")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256) VALUES (`+docID+`, 'LISR:27:II', 'Artículo 27, fracción II', 1, 'texto', 'texto', encode(sha256(convert_to('texto','UTF8')),'hex'))`)
	require.Error(t, err, "duplicate document ordinal must be rejected")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256) VALUES (`+docID+`, 'LISR:27:II', 'Artículo 27, fracción II', 2, 'texto', 'texto', 'bad-hash')`)
	require.Error(t, err, "malformed content sha256 must be rejected")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at) VALUES ((SELECT id FROM corpus_versions WHERE version='2099.0'), 'LIVA', 'DOF', '2098-12-31', '2099-01-01', 'https://dof.gob.mx/x', 'bad-hash', now())`)
	require.Error(t, err, "malformed source sha256 must be rejected")
	versionID := `(SELECT id FROM corpus_versions WHERE version='2099.0')`
	_, err = owner.ExecContext(t.Context(), `INSERT INTO rule_legal_refs (corpus_version_id,regime_code, person_type, category_code, passage_key) VALUES (`+versionID+`, '612', 'fisica', 'software', 'LISR:27:I')`)
	require.NoError(t, err, "reference stores the stable key without binding to a passage version")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO rule_legal_refs (corpus_version_id,regime_code, person_type, category_code, passage_key) VALUES (`+versionID+`, '612', 'fisica', 'software', 'LISR:27:IV')`)
	require.NoError(t, err, "reference keys are resolved against corpus versions rather than passage IDs")
	_, err = owner.ExecContext(t.Context(), `DELETE FROM category_regime_rules WHERE regime_code='612' AND person_type='fisica' AND category_code='software'`)
	require.Error(t, err, "a curated reference restricts deletion of its category rule")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO rule_legal_refs (corpus_version_id,regime_code, person_type, category_code, passage_key) VALUES (`+versionID+`, '612', 'fisica', 'software', 'bad key')`)
	require.Error(t, err, "malformed reference key must be rejected")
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
	assert.Contains(t, plan.String(), "Bitmap Index Scan on corpus_passages_search_vector_gin")
	var matchedKey string
	require.NoError(t, tx.QueryRowContext(t.Context(), `
		SELECT passage_key FROM corpus_passages
		WHERE search_vector @@ plainto_tsquery('spanish', 'deduccion indispensable')`).Scan(&matchedKey))
	assert.Equal(t, "LISR:27:I", matchedKey)
}

func TestLegalCorpus_LifecycleAndDraftOnlyWrites(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	_, err := owner.ExecContext(t.Context(), `
		INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2099.0', 'draft');
		INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2099.1', 'draft');`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at) VALUES ((SELECT id FROM corpus_versions WHERE version='2099.0'), 'LISR', 'DOF', '2098-12-31', '2099-01-01', 'https://dof.gob.mx/x', repeat('a',64), now())`)
	require.NoError(t, err)
	docID := `(SELECT id FROM corpus_documents WHERE code='LISR')`
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256) VALUES (`+docID+`, 'LISR:27:I', 'Artículo 27', 1, 'texto', 'texto', encode(sha256(convert_to('texto','UTF8')),'hex'))`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='approved' WHERE version='2099.0'`)
	require.Error(t, err, "approval requires approver metadata")
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='approved', approved_at=now(), approved_by='CPA-1',content_digest=repeat('a',64) WHERE version='2099.0'`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='draft' WHERE version='2099.0'`)
	require.Error(t, err, "lifecycle cannot move backward")
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='active' WHERE version='2099.1'`)
	require.Error(t, err, "lifecycle cannot skip a state (draft to active)")
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='active' WHERE version='2099.0'`)
	require.NoError(t, err)
	err = execAsLegalLoader(t, owner, `INSERT INTO rule_legal_refs (corpus_version_id,regime_code,person_type,category_code,passage_key) SELECT id,'612','fisica','software','LISR:27:III' FROM corpus_versions WHERE version='2099.0'`)
	require.ErrorContains(t, err, "only be written while their corpus version is draft", "active refs are immutable")
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='approved', approved_at=now(), approved_by='CPA-1',content_digest=repeat('a',64) WHERE version='2099.1'`)
	require.NoError(t, err)
	err = execAsLegalLoader(t, owner, `INSERT INTO rule_legal_refs (corpus_version_id,regime_code,person_type,category_code,passage_key) SELECT id,'612','fisica','software','LISR:27:III' FROM corpus_versions WHERE version='2099.1'`)
	require.ErrorContains(t, err, "only be written while their corpus version is draft", "approved refs are immutable")
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='active' WHERE version='2099.1'`)
	require.Error(t, err, "there may be only one active version per fiscal year")
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='retired' WHERE version='2099.0'`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='active' WHERE version='2099.1'`)
	require.NoError(t, err, "retired release frees the fiscal year's active slot")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_versions (fiscal_year, version, status, approved_at, approved_by) VALUES (2099, '2099.2', 'active', now(), 'CPA-2')`)
	require.Error(t, err, "versions must be created as drafts")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2099.3', 'draft')`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `DELETE FROM corpus_versions WHERE version='2099.3'`)
	require.NoError(t, err, "an empty draft version may be deleted")

	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_passages SET text='cambio' WHERE passage_key='LISR:27:I'`)
	require.Error(t, err, "passages are immutable after draft")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_passages (document_id, passage_key, reference, ordinal, text, normalized_text, content_sha256) VALUES (`+docID+`, 'LISR:27:II', 'Artículo 27, fracción II', 2, 'texto', 'texto', encode(sha256(convert_to('texto','UTF8')),'hex'))`)
	require.Error(t, err, "passages cannot be inserted after draft")
	_, err = owner.ExecContext(t.Context(), `DELETE FROM corpus_passages WHERE passage_key='LISR:27:I'`)
	require.Error(t, err, "passages cannot be deleted after draft")
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_documents SET publisher='changed' WHERE code='LISR'`)
	require.Error(t, err, "documents are immutable after draft")
	_, err = owner.ExecContext(t.Context(), `INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at) VALUES ((SELECT id FROM corpus_versions WHERE version='2099.0'), 'LIVA', 'DOF', '2098-12-31', '2099-01-01', 'https://dof.gob.mx/x', repeat('a',64), now())`)
	require.Error(t, err, "documents cannot be inserted after draft")
	_, err = owner.ExecContext(t.Context(), `DELETE FROM corpus_documents WHERE code='LISR'`)
	require.Error(t, err, "documents cannot be deleted after draft")
	err = execAsLegalLoader(t, owner, `UPDATE corpus_documents SET publisher='loader changed' WHERE code='LISR'`)
	require.Error(t, err, "loader role must not bypass draft-only triggers")

	// A draft document cannot be moved into a non-draft version.
	_, err = owner.ExecContext(t.Context(), `
		INSERT INTO corpus_versions (fiscal_year, version, status) VALUES (2099, '2099.2', 'draft');
		INSERT INTO corpus_documents (corpus_version_id, code, publisher, dof_date, effective_from, official_url, source_sha256, retrieved_at)
		VALUES ((SELECT id FROM corpus_versions WHERE version='2099.2'), 'CFF', 'DOF', '2098-12-31', '2099-01-01', 'https://dof.gob.mx/x', repeat('c',64), now())`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_documents SET corpus_version_id = (SELECT id FROM corpus_versions WHERE version='2099.1') WHERE code='CFF'`)
	require.Error(t, err, "a document cannot move into an active version")

	// The loader can never approve its own load.
	err = execAsLegalLoader(t, owner, `UPDATE corpus_versions SET status='approved', approved_at=now(), approved_by='loader' WHERE version='2099.2'`)
	require.Error(t, err, "loader has no UPDATE on corpus_versions")
}

func TestLegalCorpusMigration_DownToPreviousAndUp(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	p, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	_, err = p.DownTo(t.Context(), 20261219180000)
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
