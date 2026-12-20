//go:build integration

package migrations_test

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

// M7-4.3 / M7-4.6: security review M7-1 F1 (the audit source is not caller-settable
// around the reason rule) and F2 (account deletion keeps another user's conflict
// evidence, pseudonymized with the keyed user hash).

const (
	insertCompRowSQL = "INSERT INTO entitlements (user_id, kind, source, starts_at) VALUES ($1, 'comp', 'admin', now())"
	deleteCompRowSQL = "DELETE FROM entitlements WHERE kind = 'comp' AND user_id = $1"
	deleteProRowSQL  = "DELETE FROM entitlements WHERE kind = 'pro' AND user_id = $1"
	// attackerHash stands for the keyed user hash the API computes (userhash).
	attackerHash = "0123456789abcdef0123456789abcdef"
	purgeForUser = "SELECT purge_revenuecat_events_for_user($1::uuid, $2)"
)

// withSettings runs query (with $1 = userID) in userID's context on conn after
// setting the given app.* values transaction-locally.
func withSettings(t *testing.T, conn *sql.DB, userID string, settings map[string]string, query string) error {
	t.Helper()
	return pgtest.AsUser(t.Context(), conn, userID, func(tx *sql.Tx) error {
		for name, value := range settings {
			if _, err := tx.ExecContext(t.Context(), "SELECT set_config($1, $2, true)", name, value); err != nil {
				return err
			}
		}
		_, err := tx.ExecContext(t.Context(), query, userID)
		return err
	})
}

// F1: a comp change outside an account deletion is always an operator change with a
// reason; a pro change is always RevenueCat's; account_deletion is only the cascade.
func TestSubscriptions_AuditSourceIsNotCallerSettable(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA, userB)
	owner := db.Connect(t, pgtest.RoleOwner)
	webhook := db.Connect(t, pgtest.RoleWebhook)

	asCompAdmin := func(userID string, settings map[string]string, query string) error {
		return inRole(t, owner, roleCompAdmin, userID, settings, func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), query, userID)
			return err
		})
	}

	t.Run("a comp grant under a spoofed source is refused", func(t *testing.T) {
		for _, source := range []string{"revenuecat", "account_deletion"} {
			err := asCompAdmin(userA, map[string]string{"app.audit_source": source, "app.audit_reason": "skip the reason"}, insertCompRowSQL)
			requireSQLState(t, err, sqlstateCheckViolation)
		}
	})

	t.Run("a blank reason is no reason (security review M7-4 I1)", func(t *testing.T) {
		for _, blank := range []string{"   ", " \t  ", "  x  "} {
			err := asCompAdmin(userA, map[string]string{"app.audit_reason": blank}, insertCompRowSQL)
			requireSQLState(t, err, sqlstateCheckViolation)
		}
	})

	require.NoError(t, compAdminExec(t, owner, userA, insertCompRowSQL, "support grant"))

	t.Run("a comp revocation needs the reason, with or without a source", func(t *testing.T) {
		requireSQLState(t, asCompAdmin(userA, map[string]string{}, deleteCompRowSQL), sqlstateCheckViolation)
		requireSQLState(t, asCompAdmin(userA, map[string]string{"app.audit_source": "comp_cli"}, deleteCompRowSQL), sqlstateCheckViolation)
		requireSQLState(t, asCompAdmin(userA, map[string]string{"app.audit_source": "account_deletion"}, deleteCompRowSQL), sqlstateCheckViolation)
	})

	t.Run("the owner's comp policy is held to the same rule", func(t *testing.T) {
		err := withSettings(t, owner, userA, map[string]string{"app.audit_source": "account_deletion"}, deleteCompRowSQL)
		requireSQLState(t, err, sqlstateCheckViolation)
	})

	t.Run("an operator revocation with a reason and no source is recorded as comp_cli", func(t *testing.T) {
		require.NoError(t, asCompAdmin(userA, map[string]string{"app.audit_reason": "support revoke"}, deleteCompRowSQL))
		assert.Equal(t, []string{"granted/comp/comp_cli", "revoked/comp/comp_cli"}, auditRows(t, owner, userA))
	})

	t.Run("a pro change is never comp_cli nor account_deletion while the account exists", func(t *testing.T) {
		for _, source := range []string{"comp_cli", "account_deletion"} {
			err := withSettings(t, webhook, userB, map[string]string{"app.audit_source": source, "app.audit_reason": "spoof"}, insertProSQL)
			requireSQLState(t, err, sqlstateCheckViolation)
		}
		seedAs(t, webhook, userB, insertProSQL)
		err := withSettings(t, webhook, userB, map[string]string{"app.audit_source": "account_deletion"}, deleteProRowSQL)
		requireSQLState(t, err, sqlstateCheckViolation)
		require.NoError(t, withSettings(t, webhook, userB, map[string]string{}, deleteProRowSQL))
		assert.Equal(t, []string{"granted/pro/revenuecat", "revoked/pro/revenuecat"}, auditRows(t, owner, userB),
			"a pro revocation without a source is RevenueCat's, never an account deletion")
	})

	t.Run("the account deletion cascade is account_deletion whatever the session says", func(t *testing.T) {
		seedAs(t, webhook, userB, insertProSQL)
		require.NoError(t, compAdminExec(t, owner, userB, insertCompRowSQL, "support grant"))
		err := withSettings(t, app, userB, map[string]string{"app.audit_source": "comp_cli", "app.audit_reason": "spoofed"},
			"DELETE FROM users WHERE id = $1")
		require.NoError(t, err)
		assert.Equal(t, []string{
			"granted/pro/revenuecat", "revoked/pro/revenuecat",
			"granted/pro/revenuecat", "granted/comp/comp_cli",
			"revoked/comp/account_deletion", "revoked/pro/account_deletion",
		}, sortedTail(auditRows(t, owner, userB), 2))
	})
}

// sortedTail sorts the last n rows (one statement's rows share its timestamp, so
// their order is not defined) and returns the whole slice.
func sortedTail(rows []string, n int) []string {
	if len(rows) < n {
		return rows
	}
	tail := rows[len(rows)-n:]
	if tail[0] > tail[1] {
		tail[0], tail[1] = tail[1], tail[0]
	}
	return rows
}

// insertEvidenceSQL stores an inbox row with an explicit identity set.
const insertEvidenceSQL = `INSERT INTO revenuecat_events
	(event_id, type, environment, app_user_id, user_ids, event_at, projection, body_sha256, outcome)
	VALUES ($1, $2, 'SANDBOX', $3, $4::uuid[], now(), $5::jsonb, decode(repeat('ab', 32), 'hex'), $6)`

type inboxRow struct {
	appUserID  string
	userIDs    []string
	projection map[string]any
}

func readInboxRow(t *testing.T, webhook *sql.DB, eventID string) (inboxRow, bool) {
	t.Helper()
	var row inboxRow
	var ids sql.NullString
	var raw []byte
	err := webhook.QueryRowContext(t.Context(),
		"SELECT app_user_id, array_to_string(user_ids, ','), projection FROM revenuecat_events WHERE event_id = $1", eventID).
		Scan(&row.appUserID, &ids, &raw)
	if err == sql.ErrNoRows {
		return inboxRow{}, false
	}
	require.NoError(t, err)
	if ids.String != "" {
		row.userIDs = splitComma(ids.String)
	}
	require.NoError(t, json.Unmarshal(raw, &row.projection))
	return row, true
}

func splitComma(s string) []string {
	var out []string
	start := 0
	for i := range len(s) {
		if s[i] == ',' {
			out = append(out, s[start:i])
			start = i + 1
		}
	}
	return append(out, s[start:])
}

// F2: the attacker's deletion keeps the victim's conflict and transfer evidence until
// the 90-day purge, with the attacker's id replaced by the keyed user hash; rows that
// name only the deleted user go.
func TestSubscriptions_DeletionKeepsOtherUsersEvidence(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA, userB)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	upperA := "00000000-0000-4000-8000-00000000000A"

	seed := func(eventID, typ, appUserID, userIDs, projection, outcome string) {
		t.Helper()
		_, err := webhook.ExecContext(t.Context(), insertEvidenceSQL, eventID, typ, appUserID, userIDs, projection, outcome)
		require.NoError(t, err)
	}
	seed("evt-conflict", "INITIAL_PURCHASE", userA, "{"+userA+","+userB+"}",
		`{"app_user_id":"`+userA+`","original_app_user_id":"`+userB+`","aliases":["`+upperA+`","`+userB+`","$RCAnonymousID:x"]}`,
		"conflict_multi_user")
	seed("evt-transfer", "TRANSFER", userB, "{"+userB+"}",
		`{"transferred_from":["`+userA+`"],"transferred_to":["`+userB+`"],"aliases":null}`, "processed")
	seed("evt-own", "INITIAL_PURCHASE", userA, "{"+userA+"}",
		`{"app_user_id":"`+userA+`","aliases":["`+userA+`","$RCAnonymousID:y"]}`, "processed")
	seed("evt-victim-only", "RENEWAL", userB, "{"+userB+"}", `{"app_user_id":"`+userB+`"}`, "processed")

	t.Run("a malformed hash is refused", func(t *testing.T) {
		for _, hash := range []string{"", "not-a-hash", userA, "0123456789ABCDEF0123456789ABCDEF"} {
			_, err := execAsUser(t, app, userA, purgeForUser, userA, hash)
			requireSQLState(t, err, sqlstateInvalidParameterValue)
		}
	})

	t.Run("the single-argument purge is gone", func(t *testing.T) {
		var exists bool
		require.NoError(t, app.QueryRowContext(t.Context(),
			"SELECT to_regprocedure('public.purge_revenuecat_events_for_user(uuid)') IS NOT NULL").Scan(&exists))
		assert.False(t, exists, "no path may delete another user's evidence")
	})

	var touched int
	require.NoError(t, pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
		return tx.QueryRowContext(t.Context(), purgeForUser, userA, attackerHash).Scan(&touched)
	}))
	assert.Equal(t, 3, touched, "two pseudonymized, one deleted")

	_, ok := readInboxRow(t, webhook, "evt-own")
	assert.False(t, ok, "a row naming only the deleted user is deleted")

	conflict, ok := readInboxRow(t, webhook, "evt-conflict")
	require.True(t, ok, "the victim's conflict evidence survives")
	assert.Equal(t, attackerHash, conflict.appUserID)
	assert.Equal(t, []string{userB}, conflict.userIDs)
	assert.Equal(t, attackerHash, conflict.projection["app_user_id"])
	assert.Equal(t, userB, conflict.projection["original_app_user_id"])
	assert.Equal(t, []any{attackerHash, userB, "$RCAnonymousID:x"}, conflict.projection["aliases"],
		"an upper-case spelling of the id is replaced too")

	transfer, ok := readInboxRow(t, webhook, "evt-transfer")
	require.True(t, ok, "the victim's transfer evidence survives")
	assert.Equal(t, userB, transfer.appUserID)
	assert.Equal(t, []any{attackerHash}, transfer.projection["transferred_from"])
	assert.Equal(t, []any{userB}, transfer.projection["transferred_to"])
	assert.Nil(t, transfer.projection["aliases"], "a JSON null list is left alone")

	victim, ok := readInboxRow(t, webhook, "evt-victim-only")
	require.True(t, ok)
	assert.Equal(t, userB, victim.appUserID)

	t.Run("the victim's own deletion later still keeps the pseudonymized evidence", func(t *testing.T) {
		const victimHash = "fedcba9876543210fedcba9876543210"
		require.NoError(t, pgtest.AsUser(t.Context(), app, userB, func(tx *sql.Tx) error {
			return tx.QueryRowContext(t.Context(), purgeForUser, userB, victimHash).Scan(&touched)
		}))
		_, ok := readInboxRow(t, webhook, "evt-victim-only")
		assert.False(t, ok)
		conflict, ok := readInboxRow(t, webhook, "evt-conflict")
		require.True(t, ok, "the attacker's hash still names another party")
		assert.Empty(t, conflict.userIDs)
		assert.Equal(t, victimHash, conflict.projection["original_app_user_id"])
	})
}

// purgeCandidatesSQL is the account-deletion purge's candidate scan (migration
// 20261220000900), with the user id inlined as the function does.
const purgeCandidatesSQL = `SELECT e.event_id FROM public.revenuecat_events e
 WHERE e.user_ids @> ARRAY['%[1]s'::uuid]
    OR public.revenuecat_event_identities(e.app_user_id, e.projection) @> ARRAY['%[1]s']
   FOR UPDATE`

// TestSubscriptions_DeletionPurgeUsesIndexes: over a 5000-row inbox the purge's
// candidate scan is a BitmapOr of the user_ids and identities GIN indexes, never a
// sequential scan (code review M7-4 m3). Planned as the definer role, so its policies'
// quals are in the plan.
func TestSubscriptions_DeletionPurgeUsesIndexes(t *testing.T) {
	db := pgtest.NewDatabase(t)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	_, err := webhook.ExecContext(t.Context(), `INSERT INTO revenuecat_events
	(event_id, type, environment, app_user_id, user_ids, event_at, projection, body_sha256, outcome)
	SELECT 'evt-bulk-' || n, 'RENEWAL', 'PRODUCTION', u, ARRAY[u::uuid], now(),
	       jsonb_build_object('app_user_id', u, 'aliases', jsonb_build_array(u, '$RCAnonymousID:' || n)),
	       decode(repeat('ab', 32), 'hex'), 'processed'
	  FROM generate_series(1, 5000) AS n,
	       LATERAL (SELECT lpad(to_hex(n), 8, '0') || '-0000-4000-8000-000000000000' AS u) AS id`)
	require.NoError(t, err)
	owner := db.Connect(t, pgtest.RoleOwner)
	_, err = owner.ExecContext(t.Context(), `ANALYZE revenuecat_events`)
	require.NoError(t, err)

	tx, err := owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback() }()
	_, err = tx.ExecContext(t.Context(), "SET LOCAL ROLE cc_worker_definer")
	require.NoError(t, err)
	rows, err := tx.QueryContext(t.Context(), "EXPLAIN "+fmt.Sprintf(purgeCandidatesSQL, userA))
	require.NoError(t, err)
	var plan string
	for rows.Next() {
		var line string
		require.NoError(t, rows.Scan(&line))
		plan += line + "\n"
	}
	require.NoError(t, rows.Err())
	require.NoError(t, rows.Close())

	assert.Contains(t, plan, "revenuecat_events_identities_idx", plan)
	assert.Contains(t, plan, "revenuecat_events_user_ids_idx", plan)
	assert.NotContains(t, plan, "Seq Scan", plan)

	var body string
	require.NoError(t, owner.QueryRowContext(t.Context(),
		`SELECT pg_get_functiondef('public.purge_revenuecat_events_for_user(uuid, text)'::regprocedure)`).Scan(&body))
	assert.Contains(t, body, "WHERE e.user_ids @> ARRAY[p_user_id]", "the function scans as planned here")
	assert.Contains(t, body, "OR public.revenuecat_event_identities(e.app_user_id, e.projection) @> ARRAY[uid]")
}

// TestSubscriptions_EventIdentities: the indexed expression reads exactly the
// identity fields the purge rewrites, lower-cased, skipping nulls and non-lists.
func TestSubscriptions_EventIdentities(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	var got string
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT array_to_string(revenuecat_event_identities($1, $2::jsonb), ',')`,
		"ABC", `{"original_app_user_id":"Orig","aliases":["A1",null,"a2"],"transferred_from":["F"],"transferred_to":"not-a-list","product_id":"p"}`).
		Scan(&got))
	assert.Equal(t, "abc,orig,a1,a2,f", got)
}
