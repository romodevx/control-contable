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
const aiConsentWithdrawalVersion = 20261218100000

func TestAIConsentAndIdempotency_RLSIsolatesUsers(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA, userB)
	hash := make([]byte, 32)
	hash[0] = 1

	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		if _, err := tx.ExecContext(t.Context(), `INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v2')`, userA); err != nil {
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
	_, err := execAsUser(t, app, userB, `INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v2')`, userA)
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
	_, err := execAsUser(t, app, userA, `INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v2')`, userA)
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

func TestAIConsentWithdrawal_RLSAndColumnPrivileges(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA, userB)
	require.NoError(t, pgtest.AsUser(t.Context(), app, userB, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), `INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v2')`, userB)
		return err
	}))

	// A cannot withdraw B's row through the RLS-filtered update predicate.
	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		result, err := tx.ExecContext(t.Context(), `UPDATE ai_consents SET withdrawn_at = now() WHERE user_id = $1`, userB)
		if err != nil {
			return err
		}
		rows, err := result.RowsAffected()
		if err != nil {
			return err
		}
		assert.Zero(t, rows)
		return nil
	}))
	require.NoError(t, pgtest.AsUser(t.Context(), app, userB, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), `UPDATE ai_consents SET withdrawn_at = now() WHERE user_id = $1`, userB)
		return err
	}))

	// The application role receives UPDATE on withdrawn_at only.
	for _, column := range []string{"accepted_at", "user_id", "version"} {
		_, err := execAsUser(t, app, userB, `UPDATE ai_consents SET `+column+` = `+column+` WHERE user_id = $1`, userB)
		requireSQLState(t, err, sqlstateInsufficientPrivilege)
	}

	// A withdrawn row is outside the USING clause, so clearing withdrawn_at to
	// restore consent touches nothing.
	cleared, err := execAsUser(t, app, userB, `UPDATE ai_consents SET withdrawn_at = NULL WHERE user_id = $1`, userB)
	require.NoError(t, err)
	assert.Zero(t, cleared)

	// On an active row, any update must withdraw it: the RLS WITH CHECK (not the
	// column grant) rejects a new row whose withdrawn_at is still NULL.
	require.NoError(t, pgtest.AsUser(t.Context(), app, userB, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), `INSERT INTO ai_consents (user_id, version) VALUES ($1, '2027-01-v3')`, userB)
		return err
	}))
	_, err = execAsUser(t, app, userB, `UPDATE ai_consents SET withdrawn_at = NULL WHERE user_id = $1 AND version = '2027-01-v3'`, userB)
	requireSQLState(t, err, sqlstateInsufficientPrivilege)

	// A withdrawn audit record cannot be rewritten with another timestamp.
	rows, err := execAsUser(t, app, userB, `UPDATE ai_consents SET withdrawn_at = now() WHERE user_id = $1 AND version = '2026-12-v2'`, userB)
	require.NoError(t, err)
	assert.Zero(t, rows, "already withdrawn consent is immutable")

	// The application role cannot delete consent history.
	_, err = execAsUser(t, app, userB, `DELETE FROM ai_consents WHERE user_id = $1`, userB)
	requireSQLState(t, err, sqlstateInsufficientPrivilege)

	require.NoError(t, pgtest.AsUser(t.Context(), app, userB, func(tx *sql.Tx) error {
		var withdrawn sql.NullTime
		if err := tx.QueryRowContext(t.Context(), `SELECT withdrawn_at FROM ai_consents WHERE user_id = $1 AND version = '2026-12-v2'`, userB).Scan(&withdrawn); err != nil {
			return err
		}
		assert.True(t, withdrawn.Valid, "B can withdraw their own consent")
		return nil
	}))
}

func TestAIConsentWithdrawalMigration_DownRefusesRepeatedHistory(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA)
	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		for _, stmt := range []string{
			`INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v2')`,
			`UPDATE ai_consents SET withdrawn_at = now() WHERE user_id = $1`,
			`INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v2')`,
		} {
			if _, err := tx.ExecContext(t.Context(), stmt, userA); err != nil {
				return err
			}
		}
		return nil
	}))
	p, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	_, err = p.DownTo(t.Context(), aiConsentIdempotencyVersion)
	require.ErrorContains(t, err, "roll forward instead")
	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		var rows int
		if err := tx.QueryRowContext(t.Context(), `SELECT count(*) FROM ai_consents`).Scan(&rows); err != nil {
			return err
		}
		assert.Equal(t, 2, rows, "consent history is never deleted")
		return nil
	}))
}

func TestAIConsentWithdrawalMigration_DownRefusesWithdrawnRow(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA)
	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), `INSERT INTO ai_consents (user_id, version) VALUES ($1, '2026-12-v2')`, userA)
		if err != nil {
			return err
		}
		_, err = tx.ExecContext(t.Context(), `UPDATE ai_consents SET withdrawn_at = now() WHERE user_id = $1`, userA)
		return err
	}))
	p, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	_, err = p.DownTo(t.Context(), aiConsentIdempotencyVersion)
	require.ErrorContains(t, err, "roll forward instead")
	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		var rows int
		var withdrawn sql.NullTime
		if err := tx.QueryRowContext(t.Context(), `SELECT count(*), max(withdrawn_at) FROM ai_consents`).Scan(&rows, &withdrawn); err != nil {
			return err
		}
		assert.Equal(t, 1, rows, "consent row remains after refused rollback")
		assert.True(t, withdrawn.Valid, "withdrawal remains recorded")
		return nil
	}))
}

func TestAIConsentWithdrawalMigration_DownUp(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	p, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	_, err = p.DownTo(t.Context(), aiConsentIdempotencyVersion)
	require.NoError(t, err)
	_, err = p.Up(t.Context())
	require.NoError(t, err)
	assert.Equal(t, goose.StateApplied, migrationState(t, p, aiConsentWithdrawalVersion))
}
