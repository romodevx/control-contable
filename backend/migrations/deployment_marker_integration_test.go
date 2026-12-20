//go:build integration

package migrations_test

import (
	"database/sql"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

const upsertMarkerSQL = `INSERT INTO deployment_marker (environment) VALUES ($1)
ON CONFLICT (singleton) DO UPDATE SET environment = excluded.environment, set_at = now()`

// TestDeploymentMarker: one row naming the environment (cmd/comp's target check,
// security review M7-4 R3), written only by cc_owner and read only by cc_comp_admin.
func TestDeploymentMarker(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)

	readAsCompAdmin := func(t *testing.T) (string, error) {
		t.Helper()
		var env string
		err := inRole(t, owner, roleCompAdmin, userA, map[string]string{}, func(tx *sql.Tx) error {
			return tx.QueryRowContext(t.Context(), `SELECT environment FROM deployment_marker`).Scan(&env)
		})
		return env, err
	}

	_, err := readAsCompAdmin(t)
	require.ErrorIs(t, err, sql.ErrNoRows, "a fresh database has no marker")

	_, err = owner.ExecContext(t.Context(), upsertMarkerSQL, "production")
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), upsertMarkerSQL, "staging")
	require.NoError(t, err, "the owner may correct it")
	env, err := readAsCompAdmin(t)
	require.NoError(t, err)
	assert.Equal(t, "staging", env)

	t.Run("a single row of a known environment", func(t *testing.T) {
		_, err := owner.ExecContext(t.Context(), `INSERT INTO deployment_marker (singleton, environment) VALUES (false, 'dev')`)
		requireSQLState(t, err, sqlstateCheckViolation)
		_, err = owner.ExecContext(t.Context(), `INSERT INTO deployment_marker (environment) VALUES ('dev')`)
		requireSQLState(t, err, sqlstateUniqueViolation)
		_, err = owner.ExecContext(t.Context(), upsertMarkerSQL, "prod")
		requireSQLState(t, err, sqlstateCheckViolation)
	})

	t.Run("cc_comp_admin cannot write it", func(t *testing.T) {
		for _, stmt := range []string{
			`UPDATE deployment_marker SET environment = 'dev'`,
			`DELETE FROM deployment_marker`,
			`INSERT INTO deployment_marker (environment) VALUES ('dev')`,
			`TRUNCATE deployment_marker`,
		} {
			err := inRole(t, owner, roleCompAdmin, userA, map[string]string{}, func(tx *sql.Tx) error {
				_, err := tx.ExecContext(t.Context(), stmt)
				return err
			})
			requireSQLState(t, err, sqlstateInsufficientPrivilege)
		}
	})

	t.Run("no runtime or operator login reads or writes it", func(t *testing.T) {
		for _, role := range []pgtest.Role{pgtest.RoleApp, pgtest.RoleWebhook, pgtest.RoleWorker, pgtest.RoleCompOperator} {
			conn := db.Connect(t, role)
			_, err := conn.ExecContext(t.Context(), `SELECT environment FROM deployment_marker`)
			requireSQLState(t, err, sqlstateInsufficientPrivilege)
			_, err = conn.ExecContext(t.Context(), `UPDATE deployment_marker SET environment = 'dev'`)
			requireSQLState(t, err, sqlstateInsufficientPrivilege)
		}
	})

	env, err = readAsCompAdmin(t)
	require.NoError(t, err)
	assert.Equal(t, "staging", env, "nothing above changed it")
}
