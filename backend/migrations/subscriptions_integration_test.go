//go:build integration

package migrations_test

import (
	"database/sql"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

// M7-1.1 (PLAN-subscriptions §4, ADR-0019, threat model M7).

const (
	insertSubscriptionSQL = `INSERT INTO subscriptions (user_id, state, rc_state_at)
		VALUES ($1::uuid, 'none', now())`
	// insertInboxEventSQL stores an event naming $2 (a user id) as RevenueCat's app_user_id.
	insertInboxEventSQL = `INSERT INTO revenuecat_events
		(event_id, type, environment, app_user_id, user_ids, event_at, projection, body_sha256, received_at)
		VALUES ($1, 'INITIAL_PURCHASE', 'SANDBOX', $2::text, ARRAY[$2::text::uuid], now(), '{}', decode(repeat('ab', 32), 'hex'), $3)`
	countInboxForUserSQL = "SELECT count(*) FROM revenuecat_events WHERE $1::uuid = ANY(user_ids)"
	auditRowsSQL         = `SELECT action || '/' || kind || '/' || source FROM entitlement_audit
		WHERE user_id = $1::uuid ORDER BY at, id`
	roleCompAdmin = "cc_comp_admin"
)

// inRole runs fn in one transaction of the owner's connection after SET LOCAL ROLE role
// with app.current_user_id = userID and the given app.* settings; it commits on success.
func inRole(t *testing.T, owner *sql.DB, role, userID string, settings map[string]string, fn func(*sql.Tx) error) error {
	t.Helper()
	tx, err := owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback() }()
	_, err = tx.ExecContext(t.Context(), "SELECT set_config('role', $1, true)", role)
	require.NoError(t, err)
	settings["app.current_user_id"] = userID
	for name, value := range settings {
		_, err = tx.ExecContext(t.Context(), "SELECT set_config($1, $2, true)", name, value)
		require.NoError(t, err)
	}
	if err := fn(tx); err != nil {
		return err
	}
	return tx.Commit()
}

// compAdminExec runs query (with $1 = userID) as cc_comp_admin for userID.
func compAdminExec(t *testing.T, owner *sql.DB, userID, query, reason string) error {
	t.Helper()
	settings := map[string]string{"app.audit_source": "comp_cli"}
	if reason != "" {
		settings["app.audit_reason"] = reason
	}
	return inRole(t, owner, roleCompAdmin, userID, settings, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), query, userID)
		return err
	})
}

// auditRows reads userID's audit trail as the operator role, the only reader.
func auditRows(t *testing.T, owner *sql.DB, userID string) []string {
	t.Helper()
	var rows []string
	require.NoError(t, inRole(t, owner, roleCompAdmin, userID, map[string]string{}, func(tx *sql.Tx) error {
		r, err := tx.QueryContext(t.Context(), auditRowsSQL, userID)
		if err != nil {
			return err
		}
		defer func() { _ = r.Close() }()
		for r.Next() {
			var row string
			if err := r.Scan(&row); err != nil {
				return err
			}
			rows = append(rows, row)
		}
		return r.Err()
	}))
	return rows
}

func countInbox(t *testing.T, webhook *sql.DB, userID string) int {
	t.Helper()
	var n int
	require.NoError(t, webhook.QueryRowContext(t.Context(), countInboxForUserSQL, userID).Scan(&n))
	return n
}

func seedInbox(t *testing.T, webhook *sql.DB, eventID, userID, receivedAt string) {
	t.Helper()
	_, err := webhook.ExecContext(t.Context(), insertInboxEventSQL, eventID, userID, receivedAt)
	require.NoError(t, err)
}

// cc_webhook writes the mirror row only for the context user; cc_app reads only its own.
func TestSubscriptions_RLSIsolation(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA, userB)
	pgtest.AssertIsolation(t, db.Connect(t, pgtest.RoleWebhook), pgtest.IsolationSpec{
		Table: pgtest.Table{Name: "subscriptions", OwnerColumn: "user_id"},
		UserA: userA, UserB: userB, Insert: execAs(insertSubscriptionSQL),
	})

	t.Run("cc_app reads its own row only", func(t *testing.T) {
		// AssertIsolation leaves B's row in place.
		for viewer, want := range map[string]int{userA: 0, userB: 1} {
			var n int
			require.NoError(t, pgtest.AsUser(t.Context(), app, viewer, func(tx *sql.Tx) error {
				return tx.QueryRowContext(t.Context(), "SELECT count(*) FROM subscriptions WHERE user_id = $1::uuid", userB).Scan(&n)
			}))
			assert.Equal(t, want, n, "viewer %s", viewer)
		}
	})
}

// Least privilege per role (threat model T10). Each refusal is SQLSTATE 42501.
func TestSubscriptions_PrivilegeMatrix(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedUsers(t, db.Connect(t, pgtest.RoleApp), userA)
	reconcile := "SELECT subscription_reconcile_users('near_expiry', interval '6 hours', NULL, 10)"
	refused := map[pgtest.Role][]string{
		pgtest.RoleApp: {
			"SELECT 1 FROM revenuecat_events",
			"SELECT 1 FROM entitlement_audit",
			"INSERT INTO subscriptions (user_id, state, rc_state_at) VALUES ('" + userA + "', 'none', now())",
			"UPDATE subscriptions SET will_renew = true",
			"DELETE FROM subscriptions",
			"UPDATE entitlement_audit SET reason = 'x'",
			"DELETE FROM entitlement_audit",
			reconcile,
			"SELECT purge_revenuecat_events(90)",
			"SELECT purge_entitlement_audit(730)",
		},
		pgtest.RoleWorker: {
			"SELECT 1 FROM subscriptions",
			"SELECT 1 FROM revenuecat_events",
			"SELECT 1 FROM entitlement_audit",
			"SELECT purge_revenuecat_events_for_user('" + userA + "', '" + attackerHash + "')",
			"SELECT redact_entitlement_audit_for_user('" + userA + "')",
		},
		pgtest.RoleWebhook: {
			reconcile,
			"SELECT 1 FROM entitlement_audit",
			"INSERT INTO entitlement_audit (action, kind, user_id, operator, source) VALUES ('granted', 'pro', '" + userA + "', 'x', 'revenuecat')",
			"UPDATE entitlement_audit SET reason = 'x'",
			"DELETE FROM entitlement_audit",
			"DELETE FROM revenuecat_events",
			"UPDATE revenuecat_events SET body_sha256 = body_sha256",
			"SELECT purge_revenuecat_events(90)",
			"SELECT purge_revenuecat_events_for_user('" + userA + "', '" + attackerHash + "')",
			"SELECT redact_entitlement_audit_for_user('" + userA + "')",
		},
	}
	for role, queries := range refused {
		conn := db.Connect(t, role)
		for _, query := range queries {
			t.Run(string(role)+" refused: "+query, func(t *testing.T) {
				_, err := conn.ExecContext(t.Context(), query)
				requireSQLState(t, err, sqlstateInsufficientPrivilege)
			})
		}
	}

	allowed := map[pgtest.Role][]string{
		pgtest.RoleWorker:  {reconcile, "SELECT purge_revenuecat_events(90)", "SELECT purge_entitlement_audit(730)"},
		pgtest.RoleWebhook: {"SELECT 1 FROM revenuecat_events"},
	}
	for role, queries := range allowed {
		conn := db.Connect(t, role)
		for _, query := range queries {
			t.Run(string(role)+" allowed: "+query, func(t *testing.T) {
				_, err := conn.ExecContext(t.Context(), query)
				require.NoError(t, err)
			})
		}
	}

	t.Run("cc_comp_admin", func(t *testing.T) {
		owner := db.Connect(t, pgtest.RoleOwner)
		for _, query := range []string{
			"SELECT 1 FROM revenuecat_events",
			"SELECT 1 FROM subscriptions",
			"UPDATE entitlement_audit SET reason = 'x'",
			"DELETE FROM entitlement_audit",
			"INSERT INTO entitlement_audit (action, kind, user_id, operator, source) VALUES ('granted', 'comp', '" + userA + "', 'x', 'comp_cli')",
			reconcile,
		} {
			err := inRole(t, owner, roleCompAdmin, userA, map[string]string{}, func(tx *sql.Tx) error {
				_, err := tx.ExecContext(t.Context(), query)
				return err
			})
			requireSQLState(t, err, sqlstateInsufficientPrivilege)
		}
		require.NoError(t, inRole(t, owner, roleCompAdmin, userA, map[string]string{}, func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), "SELECT 1 FROM entitlement_audit")
			return err
		}), "operators read the audit")
	})
}

// cc_comp_admin writes comp rows of the context user only, with a reason; never pro or trial.
func TestSubscriptions_CompAdminWritesOnlyAuditedComp(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedUsers(t, db.Connect(t, pgtest.RoleApp), userA, userB)
	owner := db.Connect(t, pgtest.RoleOwner)
	const insertComp = "INSERT INTO entitlements (user_id, kind, source, starts_at) VALUES ($1, 'comp', 'admin', now())"

	requireSQLState(t, compAdminExec(t, owner, userA, insertProSQL, "local QA grant"), sqlstateInsufficientPrivilege)
	requireSQLState(t, compAdminExec(t, owner, userA, insertTrialSQL, "local QA grant"), sqlstateInsufficientPrivilege)
	requireSQLState(t, compAdminExec(t, owner, userA, insertComp, ""), sqlstateCheckViolation)
	err := inRole(t, owner, roleCompAdmin, userA, map[string]string{"app.audit_source": "comp_cli", "app.audit_reason": "cross user"}, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), insertComp, userB)
		return err
	})
	requireSQLState(t, err, sqlstateInsufficientPrivilege)

	require.NoError(t, compAdminExec(t, owner, userA, insertComp, "local QA grant"))
	assert.Equal(t, []string{"granted/comp/comp_cli"}, auditRows(t, owner, userA))
	assert.Empty(t, auditRows(t, owner, userB))
}

// Second pro row with the same RevenueCat subscription id, for another user: 23505.
func TestSubscriptions_UniqueProSubscriptionIndex(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedUsers(t, db.Connect(t, pgtest.RoleApp), userA, userB)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	const insertSharedPro = `INSERT INTO entitlements (user_id, kind, source, starts_at, ends_at, rc_product_id, rc_original_transaction_id)
		VALUES ($1, 'pro', 'revenuecat', now(), now() + interval '1 month', 'cc_monthly', 'GPA.shared')`
	seedAs(t, webhook, userA, insertSharedPro)
	_, err := execAsUser(t, webhook, userB, insertSharedPro, userB)
	requireSQLState(t, err, sqlstateUniqueViolation)
	seedAs(t, webhook, userB, insertProSQL) // a distinct subscription id is fine
}

// Every pro / comp change leaves exactly one audit row; nobody can rewrite or delete it.
func TestSubscriptions_AuditTrailIsAppendOnly(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	owner := db.Connect(t, pgtest.RoleOwner)

	seedAs(t, webhook, userA, insertProSQL)
	seedAs(t, webhook, userA, "UPDATE entitlements SET ends_at = ends_at + interval '1 month' WHERE kind = 'pro' AND user_id = $1")
	errRolledBack := assert.AnError
	err := pgtest.AsUser(t.Context(), webhook, userA, func(tx *sql.Tx) error {
		if _, err := tx.ExecContext(t.Context(), "UPDATE entitlements SET ends_at = now() WHERE kind = 'pro' AND user_id = $1", userA); err != nil {
			return err
		}
		return errRolledBack
	})
	require.ErrorIs(t, err, errRolledBack)
	assert.Equal(t, []string{"granted/pro/revenuecat", "updated/pro/revenuecat"}, auditRows(t, owner, userA),
		"one row per change; the rolled-back write and the trial row leave none")

	t.Run("no role mutates the audit directly", func(t *testing.T) {
		for _, role := range []pgtest.Role{pgtest.RoleApp, pgtest.RoleWebhook, pgtest.RoleWorker} {
			for _, query := range []string{"UPDATE entitlement_audit SET reason = 'changed'", "DELETE FROM entitlement_audit"} {
				_, err := db.Connect(t, role).ExecContext(t.Context(), query)
				requireSQLState(t, err, sqlstateInsufficientPrivilege)
			}
		}
		for _, query := range []string{"UPDATE entitlement_audit SET reason = 'changed'", "DELETE FROM entitlement_audit"} {
			res, err := owner.ExecContext(t.Context(), query)
			require.NoError(t, err)
			n, err := res.RowsAffected()
			require.NoError(t, err)
			assert.Zero(t, n, "FORCE RLS: the table owner matches no row")
		}
	})

	t.Run("a revocation and the account deletion cascade are recorded", func(t *testing.T) {
		seedAs(t, webhook, userA, `WITH audit AS (SELECT set_config('app.audit_source', 'revenuecat', true))
			DELETE FROM entitlements WHERE kind = 'pro' AND user_id = $1 AND EXISTS (SELECT 1 FROM audit)`)
		require.NoError(t, compAdminExec(t, owner, userA,
			"INSERT INTO entitlements (user_id, kind, source, starts_at) VALUES ($1, 'comp', 'admin', now())", "support grant"))
		seedAs(t, app, userA, "DELETE FROM users WHERE id = $1")
		assert.Equal(t, []string{
			"granted/pro/revenuecat", "updated/pro/revenuecat", "revoked/pro/revenuecat",
			"granted/comp/comp_cli", "revoked/comp/account_deletion",
		}, auditRows(t, owner, userA), "the audit outlives the account (no foreign key)")
	})
}

// C1: the per-user definers act on app.current_user_id only; any other id is refused.
func TestSubscriptions_PerUserDefinersRefuseOtherUsers(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA, userB)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	owner := db.Connect(t, pgtest.RoleOwner)
	seedInbox(t, webhook, "evt-a", userA, "now()")
	seedInbox(t, webhook, "evt-b", userB, "now()")
	for _, id := range []string{userA, userB} {
		require.NoError(t, compAdminExec(t, owner, id,
			"INSERT INTO entitlements (user_id, kind, source, starts_at) VALUES ($1, 'comp', 'admin', now())", "personal support note"))
	}
	reasonOf := func(userID string) string {
		var reason string
		require.NoError(t, inRole(t, owner, roleCompAdmin, userID, map[string]string{}, func(tx *sql.Tx) error {
			return tx.QueryRowContext(t.Context(), "SELECT reason FROM entitlement_audit WHERE user_id = $1::uuid", userID).Scan(&reason)
		}))
		return reason
	}

	for _, call := range []string{
		"SELECT purge_revenuecat_events_for_user($1::uuid, '" + attackerHash + "')",
		"SELECT redact_entitlement_audit_for_user($1::uuid)",
	} {
		t.Run(call+" as A on B", func(t *testing.T) {
			_, err := execAsUser(t, app, userA, call, userB)
			requireSQLState(t, err, sqlstateInsufficientPrivilege)
		})
		t.Run(call+" without a user context", func(t *testing.T) {
			err := pgtest.WithoutUser(t.Context(), app, func(tx *sql.Tx) error {
				_, err := tx.ExecContext(t.Context(), call, userB)
				return err
			})
			requireSQLState(t, err, sqlstateInsufficientPrivilege)
		})
	}
	assert.Equal(t, 1, countInbox(t, webhook, userB), "refused purge leaves B's inbox row")
	assert.Equal(t, "personal support note", reasonOf(userB), "refused redaction leaves B's reason")

	var purged, redacted int
	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		if err := tx.QueryRowContext(t.Context(), purgeForUser, userA, attackerHash).Scan(&purged); err != nil {
			return err
		}
		return tx.QueryRowContext(t.Context(), "SELECT redact_entitlement_audit_for_user($1::uuid)", userA).Scan(&redacted)
	}))
	assert.Equal(t, 1, purged)
	assert.Equal(t, 1, redacted)
	assert.Zero(t, countInbox(t, webhook, userA))
	assert.Equal(t, "redacted", reasonOf(userA))
	assert.Equal(t, 1, countInbox(t, webhook, userB), "the own-user purge leaves B alone")
	assert.Equal(t, "personal support note", reasonOf(userB), "the own-user redaction leaves B alone")
}

// The worker's retention purges keep their floors (90 days inbox, 2 years audit).
func TestSubscriptions_RetentionPurges(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedUsers(t, db.Connect(t, pgtest.RoleApp), userA)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	worker := db.Connect(t, pgtest.RoleWorker)
	seedInbox(t, webhook, "evt-old", userA, "2000-01-01")
	seedInbox(t, webhook, "evt-new", userA, "now()")

	for _, query := range []string{"SELECT purge_revenuecat_events(89)", "SELECT purge_entitlement_audit(729)"} {
		_, err := worker.ExecContext(t.Context(), query)
		require.Error(t, err, query)
	}
	var removed int
	require.NoError(t, worker.QueryRowContext(t.Context(), "SELECT purge_revenuecat_events(90)").Scan(&removed))
	assert.Equal(t, 1, removed)
	assert.Equal(t, 1, countInbox(t, webhook, userA), "rows inside the window stay")
}

// The worker enumerates ids only, per mode, with a user_id keyset for reenable / sweep.
func TestSubscriptions_ReconcileModes(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedUsers(t, db.Connect(t, pgtest.RoleApp), userA, userB)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	worker := db.Connect(t, pgtest.RoleWorker)
	const upsertActive = `INSERT INTO subscriptions (user_id, state, product_id, store, environment, expires_at, rc_state_at)
		VALUES ($1::uuid, 'active', 'cc_monthly', 'app_store', 'production', now() + $2::interval, now())`
	for id, until := range map[string]string{userA: "2 hours", userB: "20 days"} {
		require.NoError(t, pgtest.AsUser(t.Context(), webhook, id, func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), upsertActive, id, until)
			return err
		}))
	}
	seedAs(t, webhook, userB, insertProSQL)
	ids := func(query string, args ...any) string {
		var got string
		require.NoError(t, worker.QueryRowContext(t.Context(), "SELECT array_to_string("+query+", ',')", args...).Scan(&got))
		return got
	}
	assert.Equal(t, userA, ids("subscription_reconcile_users('near_expiry', interval '6 hours', NULL, 10)"))
	assert.Equal(t, strings.Join([]string{userA, userB}, ","), ids("subscription_reconcile_users('reenable', NULL, NULL, 10)"))
	assert.Equal(t, userB, ids("subscription_reconcile_users('reenable', NULL, $1::uuid, 10)", userA), "keyset after A")
	assert.Equal(t, userB, ids("subscription_reconcile_users('sweep', NULL, NULL, 10)"), "sweep: active rows with pro only")
	_, err := worker.ExecContext(t.Context(), "SELECT subscription_reconcile_users('everyone', NULL, NULL, 10)")
	require.Error(t, err)
	_, err = worker.ExecContext(t.Context(), "SELECT subscription_reconcile_users('sweep', NULL, NULL, 1001)")
	require.Error(t, err)
}

// Seeds 20 000 users (each with a trial; 5 % active with pro, 0.25 % near expiry) and
// checks the plans of the near-expiry and daily-sweep queries, run as their definer.
// Recorded 2026-12-19 on PostgreSQL 18 (testcontainers), copied to PLAN-subscriptions §4:
//
//	near_expiry (0.05 ms, 101 buffers):
//	  Limit -> Index Scan using subscriptions_reconcile_idx on subscriptions
//	           Index Cond: (expires_at <= (now() + '06:00:00'::interval))
//	sweep (0.18 ms, 38 buffers):
//	  Limit -> Sort (top-N) -> Hash Join (e.user_id = s.user_id)
//	    -> Index Scan using entitlements_pro_subscription_key on entitlements e
//	    -> Index Only Scan using subscriptions_daily_sweep_idx on subscriptions s (Heap Fetches: 0)
func TestSubscriptions_ExplainUsesPartialIndexes(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	owner := db.Connect(t, pgtest.RoleOwner)
	_, err := app.ExecContext(t.Context(), `DO $$
	DECLARE id uuid;
	BEGIN
	  FOR i IN 1..20000 LOOP
	    id := ('00000000-0000-4000-9000-' || lpad(to_hex(i), 12, '0'))::uuid;
	    PERFORM set_config('app.current_user_id', id::text, true);
	    INSERT INTO users (id, email_hash, email_encrypted, email_key_id, password_hash, name)
	    VALUES (id, sha256(convert_to(id::text, 'UTF8')),
	            '\x0001'::bytea || sha256(convert_to(id::text, 'UTF8')) || sha256(convert_to(id::text, 'UTF8')),
	            1, '$argon2id$v=19$m=65536,t=3,p=4$c2FsdHNhbHQ$aGFzaGhhc2hoYXNo', 'Ana');
	    INSERT INTO entitlements (user_id, kind, source, starts_at, ends_at)
	    VALUES (id, 'trial', 'registration', now(), now() + interval '7 days');
	  END LOOP;
	END $$`)
	require.NoError(t, err)
	_, err = webhook.ExecContext(t.Context(), `DO $$
	DECLARE id uuid; st text;
	BEGIN
	  FOR i IN 1..20000 LOOP
	    id := ('00000000-0000-4000-9000-' || lpad(to_hex(i), 12, '0'))::uuid;
	    st := CASE WHEN i % 20 = 0 THEN 'active' WHEN i % 3 = 0 THEN 'none' ELSE 'expired' END;
	    PERFORM set_config('app.current_user_id', id::text, true);
	    INSERT INTO subscriptions (user_id, state, product_id, store, environment, expires_at, rc_state_at)
	    VALUES (id, st,
	            CASE WHEN st = 'none' THEN NULL ELSE 'cc_monthly' END,
	            CASE WHEN st = 'none' THEN NULL ELSE 'app_store' END,
	            CASE WHEN st = 'none' THEN NULL ELSE 'production' END,
	            CASE WHEN st = 'none' THEN NULL
	                 WHEN st = 'active' AND i % 100 = 0 THEN now() + interval '1 hour'
	                 WHEN st = 'active' THEN now() + interval '20 days'
	                 ELSE now() - interval '40 days' END,
	            now());
	    IF st = 'active' THEN
	      INSERT INTO entitlements (user_id, kind, source, starts_at, ends_at, rc_product_id, rc_original_transaction_id)
	      VALUES (id, 'pro', 'revenuecat', now(), now() + interval '20 days', 'cc_monthly', 'GPA.' || id::text);
	    END IF;
	  END LOOP;
	END $$`)
	require.NoError(t, err)
	for _, table := range []string{"subscriptions", "entitlements"} {
		_, err = owner.ExecContext(t.Context(), "VACUUM (ANALYZE) "+table)
		require.NoError(t, err)
	}

	queries := map[string]string{
		"subscriptions_reconcile_idx": `SELECT user_id FROM public.subscriptions
			WHERE state IN ('active','grace_period','billing_retry') AND expires_at <= now() + interval '6 hours'
			ORDER BY expires_at LIMIT 100`,
		"subscriptions_daily_sweep_idx": `SELECT s.user_id FROM public.subscriptions s
			WHERE s.state = 'active' AND s.user_id > '00000000-0000-4000-9000-000000000000'
			  AND EXISTS (SELECT 1 FROM public.entitlements e WHERE e.user_id = s.user_id AND e.kind = 'pro')
			ORDER BY s.user_id LIMIT 100`,
	}
	for index, query := range queries {
		t.Run(index, func(t *testing.T) {
			var plan []string
			require.NoError(t, inRole(t, owner, "cc_worker_definer", userA, map[string]string{}, func(tx *sql.Tx) error {
				rows, err := tx.QueryContext(t.Context(), "EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF) "+query)
				if err != nil {
					return err
				}
				defer func() { _ = rows.Close() }()
				for rows.Next() {
					var line string
					if err := rows.Scan(&line); err != nil {
						return err
					}
					plan = append(plan, line)
				}
				return rows.Err()
			}))
			joined := strings.Join(plan, "\n")
			t.Log("\n" + joined)
			assert.Contains(t, joined, index)
			assert.NotContains(t, joined, "Seq Scan on subscriptions")
		})
	}
}
