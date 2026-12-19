//go:build integration

package migrations_test

import (
	"database/sql"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

// Re-seal definer role (FU2-2, ADR-0012): the cross-user reads of the key re-seal run as
// the dedicated NOLOGIN cc_reseal_definer, whose policies are gated on the role itself
// (only its own SECURITY DEFINER functions run as it), not on the settable
// app.key_reseal_scan GUC. A re-seal rewrites a sealed column's representation only, so
// it leaves updated_at alone; any other change still stamps it.

const (
	resealDefinerRole = "cc_reseal_definer"

	// resealScanOn is what any caller could run before PR FU2-2 to widen
	// cc_worker_definer's view of taxpayers (session-level, not transaction-local).
	resealScanOn = "SET app.key_reseal_scan = 'on'"
)

var resealFunctions = []string{
	"reseal_pending_taxpayers(smallint, uuid, integer)", "reseal_pending_users(smallint, uuid, integer)",
	"reseal_pending_devices(smallint, uuid, integer)", "key_usage()",
}
var progressFunctions = []string{"key_reseal_cursor(text)", "key_reseal_save_cursor(text, text)"}

func TestResealDefiner_RolePosture(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)

	var login, bypass, inherit, schemaCreate bool
	require.NoError(t, owner.QueryRowContext(t.Context(), `
SELECT rolcanlogin, rolbypassrls, rolinherit, has_schema_privilege(rolname, 'public', 'CREATE')
FROM pg_roles WHERE rolname = $1`, resealDefinerRole).Scan(&login, &bypass, &inherit, &schemaCreate))
	assert.False(t, login, "NOLOGIN")
	assert.False(t, bypass, "NOBYPASSRLS")
	assert.False(t, inherit, "NOINHERIT")
	assert.False(t, schemaCreate, "CREATE on public is lent for the ownership transfer only")

	assert.Equal(t, []string{"cc_owner inherit=false set=true"}, queryStrings(t, owner, `
SELECT pg_get_userbyid(m.member) || ' inherit=' || m.inherit_option || ' set=' || m.set_option
FROM pg_auth_members m WHERE m.roleid = $1::regrole`, resealDefinerRole),
		"only cc_owner may SET ROLE to it (migrations), inheriting nothing; no runtime role")

	assert.Equal(t, []string{
		"devices devices_key_reseal SELECT true", "key_reseal_progress key_reseal_progress_definer ALL true",
		"taxpayers taxpayers_key_reseal SELECT true", "users users_key_reseal SELECT true",
	}, queryStrings(t, owner, `
SELECT tablename || ' ' || policyname || ' ' || cmd || ' ' || qual FROM pg_policies
WHERE $1 = ANY (roles) ORDER BY 1`, resealDefinerRole),
		"read-only on user data, writes only its own cursor table, gated on the role alone")

	assert.Equal(t, []string{
		"devices.id", "devices.token_hmac_version", "devices.token_key_id", "devices.user_id",
		"key_reseal_progress.after_id", "key_reseal_progress.target", "key_reseal_progress.updated_at",
		"taxpayers.id", "taxpayers.rfc_hash_version", "taxpayers.rfc_key_id", "taxpayers.user_id",
		"users.email_hash_version", "users.email_key_id", "users.id",
	}, queryStrings(t, owner, `
SELECT c.relname || '.' || a.attname FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid
WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND a.attnum > 0 AND NOT a.attisdropped
  AND has_column_privilege($1, c.oid, a.attnum, 'SELECT') ORDER BY 1`, resealDefinerRole),
		"ids and key/hash versions only: never a ciphertext, a hash or a name")

	assert.Equal(t, []string{"key_reseal_progress INSERT", "key_reseal_progress UPDATE"}, queryStrings(t, owner, `
SELECT c.relname || ' ' || a.privilege_type FROM pg_class c
CROSS JOIN LATERAL aclexplode(c.relacl) a
WHERE c.relnamespace = 'public'::regnamespace AND a.grantee = $1::regrole AND a.privilege_type <> 'SELECT'
ORDER BY 1`, resealDefinerRole), "no table-level write except its own cursor table")
}

func TestResealDefiner_OwnsOnlyTheResealFunctions(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	for _, fn := range resealFunctions {
		definer, fnOwner, config := definerFunction(t, owner, fn)
		assert.True(t, definer, fn)
		assert.Equal(t, resealDefinerRole, fnOwner, fn)
		assert.Equal(t, "search_path=pg_catalog, pg_temp", config, fn, "every reference is schema-qualified")
		assert.Equal(t, []string{"cc_worker"}, executors(t, owner, fn, fnOwner), fn)
	}
	assert.Len(t, queryStrings(t, owner,
		"SELECT p.oid::regprocedure::text FROM pg_proc p WHERE p.proowner = $1::regrole", resealDefinerRole),
		len(resealFunctions)+len(progressFunctions), "it owns only re-seal functions")
}

// The old gate is gone: no policy reads app.key_reseal_scan, and setting it widens no role.
func TestResealDefiner_ScanGUCNoLongerWidensAnyRole(t *testing.T) {
	f := seedResealFixture(t)

	assert.Empty(t, queryStrings(t, f.owner,
		"SELECT policyname FROM pg_policies WHERE qual LIKE '%key_reseal_scan%' OR with_check LIKE '%key_reseal_scan%'"))
	assert.Empty(t, queryStrings(t, f.owner, "SELECT proname FROM pg_proc WHERE proname = 'key_reseal_scan'"))

	t.Run("cc_worker_definer sees live taxpayers only", func(t *testing.T) {
		var n int
		require.NoError(t, pgtest.WithoutUser(t.Context(), f.owner, func(tx *sql.Tx) error {
			if _, err := tx.ExecContext(t.Context(), resealScanOn); err != nil {
				return err
			}
			if _, err := tx.ExecContext(t.Context(), "SET LOCAL ROLE "+workerDefinerRole); err != nil {
				return err
			}
			return tx.QueryRowContext(t.Context(), "SELECT count(*) FROM taxpayers").Scan(&n)
		}))
		assert.Equal(t, 3, n, "the archived taxpayer stays hidden with the GUC on")
	})

	t.Run("users and devices", func(t *testing.T) {
		for _, c := range []struct{ table, update, otherID string }{
			{"users", "UPDATE users SET email_encrypted = " + reframeSQL + ", email_key_id = $2 WHERE id = $3", userB},
			{"devices", "UPDATE devices SET token_ciphertext = " + reframeSQL + ", token_key_id = $2 WHERE id = $3", installationOf[userB]},
		} {
			for _, conn := range []struct {
				name string
				db   *sql.DB
			}{{"cc_app", f.app}, {"cc_worker", f.worker}} {
				var visible int
				var affected int64
				require.NoError(t, pgtest.AsUser(t.Context(), conn.db, userA, func(tx *sql.Tx) error {
					if _, err := tx.ExecContext(t.Context(), resealScanOn); err != nil {
						return err
					}
					if err := tx.QueryRowContext(t.Context(), "SELECT count(*) FROM "+c.table+" WHERE id = $1", c.otherID).Scan(&visible); err != nil {
						return err
					}
					if conn.name != "cc_worker" {
						return nil // cc_app has no UPDATE grant on these sealed columns
					}
					res, err := tx.ExecContext(t.Context(), c.update, "new-b", resealActiveKey, c.otherID)
					if err != nil {
						return err
					}
					affected, err = res.RowsAffected()
					return err
				}))
				assert.Zero(t, visible, "%s %s: another user's row is invisible", conn.name, c.table)
				assert.Zero(t, affected, "%s %s: another user's row is not updated", conn.name, c.table)
			}
		}
	})

	for _, c := range []struct {
		name string
		conn *sql.DB
		own  int
	}{{"cc_app", f.app, 2}, {"cc_worker", f.worker, 2}} {
		t.Run(c.name, func(t *testing.T) {
			var n int
			require.NoError(t, pgtest.AsUser(t.Context(), c.conn, userA, func(tx *sql.Tx) error {
				if _, err := tx.ExecContext(t.Context(), resealScanOn); err != nil {
					return err
				}
				return tx.QueryRowContext(t.Context(), "SELECT count(*) FROM taxpayers").Scan(&n)
			}))
			assert.Equal(t, c.own, n, "own rows only")

			require.NoError(t, pgtest.AsUser(t.Context(), c.conn, userA, func(tx *sql.Tx) error {
				if _, err := tx.ExecContext(t.Context(), resealScanOn); err != nil {
					return err
				}
				res, err := tx.ExecContext(t.Context(),
					"UPDATE taxpayers SET rfc_encrypted = "+reframeSQL+", rfc_key_id = $2 WHERE id = $3",
					"new-b", resealActiveKey, taxpayerB)
				if err != nil {
					return err
				}
				affected, err := res.RowsAffected()
				assert.Zero(t, affected, "another user's row is invisible")
				return err
			}))

			require.NoError(t, pgtest.WithoutUser(t.Context(), c.conn, func(tx *sql.Tx) error {
				if _, err := tx.ExecContext(t.Context(), resealScanOn); err != nil {
					return err
				}
				return tx.QueryRowContext(t.Context(), "SELECT count(*) FROM taxpayers").Scan(&n)
			}))
			assert.Zero(t, n, "no row without a user context")
		})
	}
}

// The whole job's loop at the SQL level: list a page, rewrite each row under its owner's
// context as cc_worker, list again. Every row (archived taxpayers too) ends on the new key.
func TestResealDefiner_ResealsEveryRow(t *testing.T) {
	f := seedResealFixture(t)
	const newKey = 3
	for _, c := range []struct{ fn, update string }{
		{"reseal_pending_taxpayers", "UPDATE taxpayers SET rfc_encrypted = " + reframeSQL + ", rfc_key_id = $2 WHERE id = $3"},
		{"reseal_pending_users", "UPDATE users SET email_encrypted = " + reframeSQL + ", email_key_id = $2 WHERE id = $3"},
		{"reseal_pending_devices", "UPDATE devices SET token_ciphertext = " + reframeSQL + ", token_key_id = $2 WHERE id = $3"},
	} {
		t.Run(c.fn, func(t *testing.T) {
			pending := pendingRows(t, f.worker, c.fn, newKey, nil, resealMaxLimit)
			require.NotEmpty(t, pending)
			for _, row := range pending {
				n, err := execAsUser(t, f.worker, row.UserID, c.update, "resealed-"+row.ID, newKey, row.ID)
				require.NoError(t, err)
				require.EqualValues(t, 1, n, row.ID)
			}
			assert.Empty(t, pendingRows(t, f.worker, c.fn, newKey, nil, resealMaxLimit))
		})
	}
	rows := queryStrings(t, f.worker, "SELECT target || ' ' || version || ' ' || row_count FROM key_usage() WHERE target LIKE '%_encrypted' OR target LIKE '%_ciphertext'")
	assert.Equal(t, []string{"devices.token_ciphertext 3 2", "taxpayers.rfc_encrypted 3 4", "users.email_encrypted 3 2"}, rows)
}

// A re-seal (sealed column + its key id only) keeps updated_at; any other change stamps it.
func TestResealDefiner_ResealKeepsUpdatedAt(t *testing.T) {
	f := seedResealFixture(t)
	for _, c := range []struct {
		table, id, reseal, normal string
		normalArgs                []any
	}{
		{
			table: "taxpayers", id: resealTaxpayerA2,
			reseal: "UPDATE taxpayers SET rfc_encrypted = " + reframeSQL + ", rfc_key_id = $2 WHERE id = $3",
			normal: "UPDATE taxpayers SET display_name = $1 WHERE id = $2", normalArgs: []any{"Ana (renamed)", resealTaxpayerA2},
		},
		{
			table: "users", id: userA,
			reseal: "UPDATE users SET email_encrypted = " + reframeSQL + ", email_key_id = $2 WHERE id = $3",
			normal: "UPDATE users SET name = $1 WHERE id = $2", normalArgs: []any{"Ana Renamed", userA},
		},
		{
			table: "devices", id: installationOf[userA],
			reseal: "UPDATE devices SET token_ciphertext = " + reframeSQL + ", token_key_id = $2 WHERE id = $3",
		},
	} {
		t.Run(c.table, func(t *testing.T) {
			before := updatedAt(t, f.app, c.table, c.id)

			n, err := execAsUser(t, f.worker, userA, c.reseal, "resealed-"+c.id, resealActiveKey+1, c.id)
			require.NoError(t, err)
			require.EqualValues(t, 1, n)
			assert.Equal(t, before, updatedAt(t, f.app, c.table, c.id), "a re-seal is not a change of the record")

			if c.normal != "" {
				n, err = execAsUser(t, f.app, userA, c.normal, c.normalArgs...)
				require.NoError(t, err)
				require.EqualValues(t, 1, n)
			} else {
				// A new token for the same installation: ciphertext and HMAC both change.
				require.False(t, claim(t, f.app, userA, installationOf[userA], "new-token-of-"+userA))
			}
			assert.NotEqual(t, before, updatedAt(t, f.app, c.table, c.id), "a normal update still stamps updated_at")
		})
	}
}

// updated_at stays trigger-owned: a hand-set value never survives. No runtime role may write
// the column today, so this test lends the grant on its own private database.
func TestResealDefiner_HandSetUpdatedAtNeverSurvives(t *testing.T) {
	f := seedResealFixture(t)
	handSet := time.Date(2000, time.January, 1, 0, 0, 0, 0, time.UTC)
	for _, c := range []struct{ table, id, reseal string }{
		{"taxpayers", resealTaxpayerA2, "UPDATE taxpayers SET rfc_encrypted = " + reframeSQL + ", rfc_key_id = $2, updated_at = $4 WHERE id = $3"},
		{"users", userA, "UPDATE users SET email_encrypted = " + reframeSQL + ", email_key_id = $2, updated_at = $4 WHERE id = $3"},
		{"devices", installationOf[userA], "UPDATE devices SET token_ciphertext = " + reframeSQL + ", token_key_id = $2, updated_at = $4 WHERE id = $3"},
	} {
		t.Run(c.table, func(t *testing.T) {
			//nolint:gosec // G202: the table name is quoted by QuoteIdent
			_, err := f.owner.ExecContext(t.Context(), "GRANT UPDATE (updated_at) ON "+pgtest.QuoteIdent(c.table)+" TO cc_worker")
			require.NoError(t, err)

			before := updatedAt(t, f.app, c.table, c.id)
			n, err := execAsUser(t, f.worker, userA, "UPDATE "+pgtest.QuoteIdent(c.table)+" SET updated_at = $1 WHERE id = $2", handSet, c.id)
			require.NoError(t, err)
			require.EqualValues(t, 1, n)
			stamped := updatedAt(t, f.app, c.table, c.id)
			assert.False(t, stamped.Equal(handSet), "an updated_at-only UPDATE is restamped")
			assert.True(t, stamped.After(before), "restamped with the transaction time")

			n, err = execAsUser(t, f.worker, userA, c.reseal, "resealed-"+c.id, resealActiveKey+1, c.id, handSet)
			require.NoError(t, err)
			require.EqualValues(t, 1, n)
			assert.True(t, stamped.Equal(updatedAt(t, f.app, c.table, c.id)), "a re-seal keeps OLD.updated_at, not the caller's value")
		})
	}
}

// The migrations just before the ones under test: rolling back to them undoes
// those migrations whatever was added after (a newer migration must not
// change which one a single Down undoes).
const (
	versionBeforeResealDefiner  = 20261024100000 // key_reseal
	versionBeforeResealProgress = 20261209100000 // key_reseal_definer_role
)

// Rollback path: Down puts the functions back under cc_worker_definer (old gate), Up re-applies.
func TestResealDefiner_DownAndUpAgain(t *testing.T) {
	f := seedResealFixture(t)
	provider, err := migrations.NewProvider(f.owner)
	require.NoError(t, err)

	// Undo the progress and definer-role migrations (and any later one).
	_, err = provider.DownTo(t.Context(), versionBeforeResealDefiner)
	require.NoError(t, err)
	for _, fn := range resealFunctions {
		_, fnOwner, _ := definerFunction(t, f.owner, fn)
		assert.Equal(t, workerDefinerRole, fnOwner, fn)
	}
	assert.Equal(t, []pendingRow{{taxpayerA, userA}, {taxpayerB, userB}},
		pendingRows(t, f.worker, "reseal_pending_taxpayers", resealActiveKey, nil, resealMaxLimit), "old functions work")

	_, err = provider.Up(t.Context()) // restore definer-role migration
	require.NoError(t, err)
	_, err = provider.Up(t.Context()) // restore progress migration
	require.NoError(t, err)
	for _, fn := range resealFunctions {
		_, fnOwner, _ := definerFunction(t, f.owner, fn)
		assert.Equal(t, resealDefinerRole, fnOwner, fn)
	}
	assert.Equal(t, []pendingRow{{taxpayerA, userA}, {taxpayerB, userB}},
		pendingRows(t, f.worker, "reseal_pending_taxpayers", resealActiveKey, nil, resealMaxLimit))
}

func TestResealProgress_LeastPrivilegeAndRollback(t *testing.T) {
	f := seedResealFixture(t)
	owner, worker := f.owner, f.worker
	provider, err := migrations.NewProvider(owner)
	require.NoError(t, err)
	for _, fn := range progressFunctions {
		definer, fnOwner, config := definerFunction(t, owner, fn)
		assert.True(t, definer)
		assert.Equal(t, resealDefinerRole, fnOwner)
		assert.Equal(t, "search_path=pg_catalog, pg_temp", config)
		assert.Equal(t, []string{"cc_worker"}, executors(t, owner, fn, fnOwner))
	}
	assert.Equal(t, []string{"cc_owner"}, queryStrings(t, owner, "SELECT tableowner FROM pg_tables WHERE tablename='key_reseal_progress'"))
	assert.Equal(t, []string{"true true"}, queryStrings(t, owner,
		"SELECT relrowsecurity::text || ' ' || relforcerowsecurity::text FROM pg_class WHERE relname='key_reseal_progress'"),
		"RLS is enabled and forced on the progress table")
	assert.Equal(t, []string{"key_reseal_progress_definer " + resealDefinerRole}, queryStrings(t, owner,
		"SELECT policyname || ' ' || array_to_string(roles, ',') FROM pg_policies WHERE tablename='key_reseal_progress'"),
		"only the re-seal definer has a policy")
	assert.Equal(t, []string{"false", "false"}, queryStrings(t, owner, `
SELECT has_table_privilege(role_name, 'key_reseal_progress', 'SELECT')::text
FROM unnest(ARRAY['cc_app', 'cc_worker']) AS role_name`))
	assert.Empty(t, queryStrings(t, owner, `SELECT privilege_type FROM aclexplode((SELECT relacl FROM pg_class WHERE relname='key_reseal_progress')) WHERE grantee=0`))
	assert.Error(t, worker.QueryRowContext(t.Context(), "SELECT key_reseal_cursor('bad.target')").Scan(new(string)))
	_, err = worker.ExecContext(t.Context(), "SELECT key_reseal_save_cursor('bad.target', 'x')")
	assert.Error(t, err)
	_, err = worker.ExecContext(t.Context(), "SELECT key_reseal_save_cursor('users.email_encrypted', 'not-a-uuid')")
	assert.Error(t, err)
	_, err = worker.ExecContext(t.Context(), "SELECT key_reseal_save_cursor('users.email_encrypted', '00000000-0000-4000-8000-000000000001')")
	require.NoError(t, err)
	assert.Equal(t, []string{"00000000-0000-4000-8000-000000000001"}, queryStrings(t, worker, "SELECT key_reseal_cursor('users.email_encrypted')"))
	app := f.app
	_, err = app.ExecContext(t.Context(), "SELECT key_reseal_cursor('users.email_encrypted')")
	assert.Error(t, err, "cc_app cannot execute progress functions")

	_, err = provider.DownTo(t.Context(), versionBeforeResealProgress)
	require.NoError(t, err)
	assert.Empty(t, queryStrings(t, owner, "SELECT tablename FROM pg_tables WHERE tablename='key_reseal_progress'"))
	_, err = provider.Up(t.Context())
	require.NoError(t, err)
	assert.Equal(t, []string{""}, queryStrings(t, worker, "SELECT key_reseal_cursor('users.email_encrypted')"))
}

func updatedAt(t *testing.T, app *sql.DB, table, id string) time.Time {
	t.Helper()
	var at time.Time
	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		return tx.QueryRowContext(t.Context(), "SELECT updated_at FROM "+pgtest.QuoteIdent(table)+" WHERE id = $1", id).Scan(&at)
	}))
	return at
}
