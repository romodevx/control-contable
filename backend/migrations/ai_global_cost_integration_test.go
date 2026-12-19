//go:build integration

package migrations_test

import (
	"database/sql"
	"testing"
	"time"

	"github.com/pressly/goose/v3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

const aiGlobalCostVersion = 20261218110000

func TestAIGlobalCostTriggerAggregatesAcrossUsersByMexicoCityDay(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA, userB)
	location, err := time.LoadLocation("America/Mexico_City")
	require.NoError(t, err)
	now := time.Date(2026, time.December, 18, 12, 0, 0, 0, location)
	day := now.Format("2006-01-02")

	for _, row := range []struct {
		user string
		cost int64
	}{{userA, 3}, {userB, 7}, {userA, 0}} {
		_, err := execAsUser(t, app, row.user, `INSERT INTO ai_usage
(user_id, kind, model, input_tokens, output_tokens, cost_micro_usd, outcome, created_at)
VALUES ($1, 'extract', 'fixture', 1, 1, $2, 'ok', $3)`, row.user, row.cost, now)
		require.NoError(t, err)
	}

	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		var ownRows int
		if err := tx.QueryRowContext(t.Context(), "SELECT count(*) FROM ai_usage").Scan(&ownRows); err != nil {
			return err
		}
		assert.Equal(t, 2, ownRows, "cc_app still cannot read another user's usage rows")
		var total int64
		if err := tx.QueryRowContext(t.Context(), "SELECT cost_micro_usd FROM ai_daily_spend WHERE day = $1", day).Scan(&total); err != nil {
			return err
		}
		assert.EqualValues(t, 10, total)
		return nil
	}))
}

func TestAIGlobalCostTriggerUsesMexicoCityCalendarDay(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA)
	location, err := time.LoadLocation("America/Mexico_City")
	require.NoError(t, err)
	firstDay := time.Date(2026, time.December, 17, 23, 59, 0, 0, location)
	secondDay := time.Date(2026, time.December, 18, 0, 1, 0, 0, location)
	for _, row := range []struct {
		createdAt time.Time
		cost      int64
	}{{firstDay, 4}, {secondDay, 6}} {
		_, err := execAsUser(t, app, userA, `INSERT INTO ai_usage
(user_id, kind, model, input_tokens, output_tokens, cost_micro_usd, outcome, created_at)
VALUES ($1, 'extract', 'fixture', 1, 1, $2, 'ok', $3)`, userA, row.cost, row.createdAt)
		require.NoError(t, err)
	}

	rows := queryStrings(t, db.Connect(t, pgtest.RoleOwner), `
SELECT day::text || ':' || cost_micro_usd::text
FROM ai_daily_spend ORDER BY day`)
	assert.Equal(t, []string{"2026-12-17:4", "2026-12-18:6"}, rows)
}

func TestAIGlobalCostTableIsReadOnlyToApp(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	owner := db.Connect(t, pgtest.RoleOwner)
	seedUsers(t, app, userA)
	location, err := time.LoadLocation("America/Mexico_City")
	require.NoError(t, err)
	now := time.Date(2026, time.December, 18, 12, 0, 0, 0, location)
	day := now.Format("2006-01-02")
	_, err = execAsUser(t, app, userA, `INSERT INTO ai_usage
(user_id, kind, model, input_tokens, output_tokens, cost_micro_usd, outcome, created_at)
VALUES ($1, 'extract', 'fixture', 1, 1, 1, 'ok', $2)`, userA, now)
	require.NoError(t, err)

	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		var total int64
		return tx.QueryRowContext(t.Context(), "SELECT cost_micro_usd FROM ai_daily_spend WHERE day = $1", day).Scan(&total)
	}))
	for _, query := range []string{
		"INSERT INTO ai_daily_spend (day, cost_micro_usd) VALUES ($1, 1)",
		"UPDATE ai_daily_spend SET cost_micro_usd = 0 WHERE day = $1",
		"DELETE FROM ai_daily_spend WHERE day = $1",
	} {
		_, err := execAsUser(t, app, userA, query, day)
		requireSQLState(t, err, sqlstateInsufficientPrivilege)
	}

	var ownerName, searchPath string
	var securityDefiner, appExecute, publicExecute, rowSecurity bool
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT r.rolname, p.prosecdef,
array_to_string(p.proconfig, ','), has_function_privilege('cc_app', p.oid, 'EXECUTE'), EXISTS (
  SELECT 1 FROM aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
  WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'
), c.relrowsecurity
FROM pg_proc p JOIN pg_roles r ON r.oid = p.proowner
CROSS JOIN pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE p.oid = 'public.ai_usage_rollup_daily_spend()'::regprocedure
  AND n.nspname = 'public' AND c.relname = 'ai_daily_spend'`).Scan(&ownerName, &securityDefiner, &searchPath, &appExecute, &publicExecute, &rowSecurity))
	assert.Equal(t, "cc_owner", ownerName)
	assert.True(t, securityDefiner)
	assert.Equal(t, "search_path=pg_catalog, public", searchPath)
	assert.False(t, appExecute)
	assert.False(t, publicExecute)
	assert.True(t, rowSecurity, "every table keeps RLS, even the non-personal global aggregate")
}

func TestAIGlobalCostMigration_DownUp(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	provider, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	_, err = provider.DownTo(t.Context(), aiGlobalCostVersion-1)
	require.NoError(t, err)
	var table sql.NullString
	var trigger sql.NullString
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT to_regclass('public.ai_daily_spend')::text").Scan(&table))
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT to_regprocedure('public.ai_usage_rollup_daily_spend()')::text").Scan(&trigger))
	assert.False(t, table.Valid)
	assert.False(t, trigger.Valid)
	_, err = provider.Up(t.Context())
	require.NoError(t, err)
	assert.Equal(t, goose.StateApplied, migrationState(t, provider, aiGlobalCostVersion))
}
