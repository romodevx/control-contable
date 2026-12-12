//go:build integration

package migrations_test

import (
	"database/sql"
	"testing"

	"github.com/pressly/goose/v3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

const aiConsentIdempotencyVersion = 20261212100000

func TestAIConsentAndIdempotency_RLSIsolatesUsers(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA, userB)
	hash := make([]byte, 32)
	hash[0] = 1

	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		if _, err := tx.ExecContext(t.Context(), `INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v1')`, userA); err != nil {
			return err
		}
		_, err := tx.ExecContext(t.Context(), `INSERT INTO ai_idempotency_keys (user_id, kind, key_hash) VALUES ($1, 'extract', $2)`, userA, hash)
		return err
	}))

	for _, table := range []string{"ai_consents", "ai_idempotency_keys"} {
		t.Run(table, func(t *testing.T) {
			require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
				var count int
				if err := tx.QueryRowContext(t.Context(), "SELECT count(*) FROM "+table).Scan(&count); err != nil {
					return err
				}
				assert.Equal(t, 1, count)
				return nil
			}))
			require.NoError(t, pgtest.AsUser(t.Context(), app, userB, func(tx *sql.Tx) error {
				var count int
				if err := tx.QueryRowContext(t.Context(), "SELECT count(*) FROM "+table).Scan(&count); err != nil {
					return err
				}
				assert.Zero(t, count, "B cannot read A's row")
				return nil
			}))
		})
	}
	_, err := execAsUser(t, app, userB, `INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v1')`, userA)
	requireSQLState(t, err, sqlstateInsufficientPrivilege)
	_, err = execAsUser(t, app, userB, `INSERT INTO ai_idempotency_keys (user_id, kind, key_hash) VALUES ($1, 'extract', $2)`, userA, hash)
	requireSQLState(t, err, sqlstateInsufficientPrivilege)
}

func TestAIConsentAndIdempotency_ConstraintsAndCascade(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA)
	for _, query := range []string{
		`INSERT INTO ai_consents (user_id, version) VALUES ($1, '')`,
		`INSERT INTO ai_consents (user_id, version) VALUES ($1, repeat('v', 33))`,
		`INSERT INTO ai_idempotency_keys (user_id, kind, key_hash) VALUES ($1, 'unknown', decode(repeat('00', 32), 'hex'))`,
		`INSERT INTO ai_idempotency_keys (user_id, kind, key_hash) VALUES ($1, 'extract', decode('00', 'hex'))`,
	} {
		_, err := execAsUser(t, app, userA, query, userA)
		requireSQLState(t, err, sqlstateCheckViolation)
	}
	hash := make([]byte, 32)
	_, err := execAsUser(t, app, userA, `INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v1')`, userA)
	require.NoError(t, err)
	_, err = execAsUser(t, app, userA, `INSERT INTO ai_idempotency_keys (user_id, kind, key_hash) VALUES ($1, 'advise', $2)`, userA, hash)
	require.NoError(t, err)
	_, err = execAsUser(t, app, userA, "DELETE FROM users WHERE id = $1", userA)
	require.NoError(t, err)
	owner := db.Connect(t, pgtest.RoleOwner)
	assert.Equal(t, []string{"0"}, queryStrings(t, owner, "SELECT count(*)::text FROM ai_consents"))
	assert.Equal(t, []string{"0"}, queryStrings(t, owner, "SELECT count(*)::text FROM ai_idempotency_keys"))
}

func TestAIConsentAndIdempotencyMigration_DownUp(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	p, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	_, err = p.DownTo(t.Context(), aiUsageVersion)
	require.NoError(t, err)
	var table sql.NullString
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT to_regclass('public.ai_consents')::text").Scan(&table))
	assert.False(t, table.Valid)
	_, err = p.Up(t.Context())
	require.NoError(t, err)
	assert.Equal(t, goose.StateApplied, migrationState(t, p, aiConsentIdempotencyVersion))
}
