//go:build integration

package postgres

import (
	"context"
	"database/sql"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

func TestRuleRefsRepositoryScopesResultsToActiveFiscalYearVersion(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	activeID := insertRuleRefVersion(t, owner, "2027.0", "LISR:27:I")
	draftID := insertRuleRefVersion(t, owner, "2027.1", "LIVA:5")
	activateVersion(t, owner, activeID)

	app := db.Connect(t, pgtest.RoleApp)
	txm, err := pgdb.NewTxManager(app)
	require.NoError(t, err)
	repo := NewRuleRefsRepository()
	var keys []string
	require.NoError(t, txm.ReadOnly(t.Context(), searchUser, func(ctx context.Context) error {
		var readErr error
		keys, readErr = repo.Refs(ctx, "software", "612", 2027)
		return readErr
	}))
	require.Equal(t, []string{"LISR:27:I"}, keys, "draft mappings must not be returned")

	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='retired' WHERE id=$1`, activeID)
	require.NoError(t, err)
	activateVersion(t, owner, draftID)
	require.NoError(t, txm.ReadOnly(t.Context(), searchUser, func(ctx context.Context) error {
		var readErr error
		keys, readErr = repo.Refs(ctx, "software", "612", 2027)
		return readErr
	}))
	require.Equal(t, []string{"LIVA:5"}, keys, "retired mappings must not be returned")
}

func insertRuleRefVersion(t *testing.T, owner *sql.DB, version, key string) string {
	t.Helper()
	var id string
	require.NoError(t, owner.QueryRowContext(t.Context(), `INSERT INTO corpus_versions(fiscal_year,version) VALUES (2027,$1) RETURNING id`, version).Scan(&id))
	_, err := owner.ExecContext(t.Context(), `INSERT INTO rule_legal_refs(corpus_version_id,regime_code,person_type,category_code,passage_key)
		VALUES ($1,'612','fisica','software',$2)`, id, key)
	require.NoError(t, err)
	return id
}
