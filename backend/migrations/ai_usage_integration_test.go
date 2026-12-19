//go:build integration

package migrations_test

import (
	"database/sql"
	"strings"
	"testing"

	"github.com/pressly/goose/v3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

const aiUsageVersion = 20261211100000

// resealProgressVersion is the migration right before ai_usage.
const resealProgressVersion = 20261209110000

func TestAIUsage_RLSIsolatesUsersAndLedgerIsAppendOnly(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA, userB)

	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), `INSERT INTO ai_usage
(user_id, kind, model, input_tokens, output_tokens, cost_micro_usd, outcome)
VALUES ($1, 'extract', 'claude-test', 1, 2, 3, 'ok')`, userA)
		return err
	}))
	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		var count int
		if err := tx.QueryRowContext(t.Context(), "SELECT count(*) FROM ai_usage").Scan(&count); err != nil {
			return err
		}
		assert.Equal(t, 1, count, "user A can read their own ledger row")
		return nil
	}))

	require.NoError(t, pgtest.AsUser(t.Context(), app, userB, func(tx *sql.Tx) error {
		var count int
		if err := tx.QueryRowContext(t.Context(), "SELECT count(*) FROM ai_usage").Scan(&count); err != nil {
			return err
		}
		assert.Zero(t, count, "user B cannot read user A's ledger row")
		return nil
	}))
	_, err := execAsUser(t, app, userB, `INSERT INTO ai_usage
(user_id, kind, model, input_tokens, output_tokens, cost_micro_usd, outcome)
VALUES ($1, 'extract', 'claude-test', 1, 2, 3, 'ok')`, userA)
	requireSQLState(t, err, sqlstateInsufficientPrivilege)

	for _, query := range []string{
		"UPDATE ai_usage SET outcome = 'error' WHERE user_id = $1",
		"DELETE FROM ai_usage WHERE user_id = $1",
	} {
		_, err := execAsUser(t, app, userA, query, userA)
		requireSQLState(t, err, sqlstateInsufficientPrivilege)
	}
}

func TestAIUsage_StoresMetadataOnly(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	assert.ElementsMatch(t, []string{
		"id", "user_id", "kind", "model", "input_tokens", "output_tokens",
		"cache_read_tokens", "cost_micro_usd", "outcome", "request_id", "created_at", "prompt_version", "corpus_version",
	}, queryStrings(t, owner, `SELECT column_name FROM information_schema.columns
WHERE table_schema = 'public' AND table_name = 'ai_usage'`))
}

func TestAIUsage_RejectsInvalidLedgerValues(t *testing.T) {
	app := pgtest.NewDatabase(t).Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA)
	for name, values := range map[string][]any{
		"kind":           {"invalid", "claude-test", 1, 2, 0, -1, "ok"},
		"outcome":        {"extract", "claude-test", 1, 2, 0, 1, "invalid"},
		"input tokens":   {"extract", "claude-test", -1, 2, 0, 1, "ok"},
		"output tokens":  {"extract", "claude-test", 1, -1, 0, 1, "ok"},
		"cache tokens":   {"extract", "claude-test", 1, 2, -1, 1, "ok"},
		"cost":           {"extract", "claude-test", 1, 2, 0, -1, "ok"},
		"model too long": {"extract", strings.Repeat("m", 65), 1, 2, 0, 1, "ok"},
	} {
		t.Run(name, func(t *testing.T) {
			_, err := execAsUser(t, app, userA, `INSERT INTO ai_usage
(user_id, kind, model, input_tokens, output_tokens, cache_read_tokens, cost_micro_usd, outcome)
VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`, userA,
				values[0], values[1], values[2], values[3], values[4], values[5], values[6])
			requireSQLState(t, err, sqlstateCheckViolation)
		})
	}
}

func TestAIUsage_FlagSeedsOffAndDemoCoreMembership(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	var enabled bool
	require.NoError(t, owner.QueryRowContext(t.Context(),
		"SELECT enabled FROM feature_flags WHERE key = 'module_aiassist'").Scan(&enabled))
	assert.False(t, enabled)
	assert.Contains(t, queryStrings(t, owner,
		"SELECT flag_key FROM flag_preset_flags WHERE preset_name = 'demo_core'"), "module_aiassist")
	assert.Contains(t, flagtest.DemoCoreKeys(), "module_aiassist")
}

func TestAIUsageMigration_DownRemovesLedgerAndFlag(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	p, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	_, err = p.DownTo(t.Context(), resealProgressVersion)
	require.NoError(t, err)
	var table sql.NullString
	var flags int
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT to_regclass('public.ai_usage')::text").Scan(&table))
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT count(*) FROM feature_flags WHERE key = 'module_aiassist'").Scan(&flags))
	assert.False(t, table.Valid)
	assert.Zero(t, flags)
	_, err = p.Up(t.Context())
	require.NoError(t, err)
	assert.Equal(t, goose.StateApplied, migrationState(t, p, aiUsageVersion))
}

func TestAIUsageBilledIndexMigration_DownUp(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	p, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	_, err = p.Up(t.Context())
	require.NoError(t, err)
	assert.Equal(t, []string{"ai_usage_user_created_idx"}, queryStrings(t, owner, `
SELECT indexname FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'ai_usage' AND indexname = 'ai_usage_user_created_idx'`))
	_, err = p.DownTo(t.Context(), aiUsageVersion)
	require.NoError(t, err)
	assert.Empty(t, queryStrings(t, owner, `
SELECT indexname FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'ai_usage' AND indexname = 'ai_usage_user_created_idx'`))
	_, err = p.Up(t.Context())
	require.NoError(t, err)
	assert.Equal(t, goose.StateApplied, migrationState(t, p, 20261212110000))
	assert.Equal(t, []string{"ai_usage_user_created_idx"}, queryStrings(t, owner, `
SELECT indexname FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'ai_usage' AND indexname = 'ai_usage_user_created_idx'`))
}

func migrationState(t *testing.T, p *goose.Provider, version int64) goose.State {
	t.Helper()
	statuses, err := p.Status(t.Context())
	require.NoError(t, err)
	for _, status := range statuses {
		if status.Source.Version == version {
			return status.State
		}
	}
	t.Fatalf("migration %d not found", version)
	return ""
}

// Account deletion is the ledger's only delete path: cc_app has no DELETE on ai_usage, so the
// users -> ai_usage cascade must still remove the rows under FORCE RLS.
func TestAIUsage_AccountDeletionCascades(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA)
	_, err := execAsUser(t, app, userA, `INSERT INTO ai_usage
(user_id, kind, model, input_tokens, output_tokens, cost_micro_usd, outcome)
VALUES ($1, 'advise', 'claude-test', 1, 2, 3, 'ok')`, userA)
	require.NoError(t, err)

	affected, err := execAsUser(t, app, userA, "DELETE FROM users WHERE id = $1", userA)
	require.NoError(t, err)
	require.EqualValues(t, 1, affected)

	owner := db.Connect(t, pgtest.RoleOwner)
	assert.Equal(t, []string{"0"}, queryStrings(t, owner, "SELECT count(*)::text FROM ai_usage"))
}
