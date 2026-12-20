//go:build integration

package main

import (
	"encoding/json"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/userhash"
)

// insertConflictEvidenceSQL stores a conflict_multi_user inbox row naming both users,
// as the webhook path files one (ADR-0019 D3, threat model C2).
const insertConflictEvidenceSQL = `INSERT INTO revenuecat_events
	(event_id, type, environment, app_user_id, user_ids, event_at, projection, body_sha256, outcome, processed_at)
	VALUES ($1, 'INITIAL_PURCHASE', 'SANDBOX', $2::text, ARRAY[$2::text::uuid, $3::text::uuid], now(),
	        jsonb_build_object('app_user_id', $2::text, 'aliases', jsonb_build_array($2::text, $3::text)),
	        decode(repeat('cd', 32), 'hex'), 'conflict_multi_user', now())`

// M7-4.6 end to end: deleteMe purges the user's own inbox rows, keeps a victim's
// conflict evidence with the deleted id replaced by the keyed user hash (security
// review M7-1 F2), redacts the audit reasons, and the pro / comp cascade leaves
// account_deletion audit rows (F1).
func TestContract_deleteMe_purgesSubscriptionData(t *testing.T) {
	env := newWebhookEnv(t)
	session := env.signUp(t, "rafa.purga@example.com", acceptableSample)
	attacker := session.User.Id.String()
	victim := env.signUp(t, "vero.victima@example.com", acceptableSample).User.Id.String()

	env.purchase(attacker)
	require.Equal(t, http.StatusOK, env.deliver(t, webhookBody("evt-own", attacker, "")).Code)
	_, holds := env.proEndsAt(t, attacker)
	require.True(t, holds, "the attacker holds pro before the deletion")
	env.grantComp(t, attacker)
	_, err := env.webhook.ExecContext(t.Context(), insertConflictEvidenceSQL, "evt-conflict", attacker, victim)
	require.NoError(t, err)

	rec := env.c.ServeOp(t, contracttest.Op("deleteMe"), env.handler,
		env.send(http.MethodDelete, "/v1/me", `{"password":"`+acceptableSample+`"}`, session.Tokens.AccessToken))
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())

	var own int
	require.NoError(t, env.webhook.QueryRowContext(t.Context(),
		`SELECT count(*) FROM revenuecat_events WHERE event_id = 'evt-own'`).Scan(&own))
	assert.Zero(t, own, "the deleted user's own events are gone")

	hash := userhash.NewDev().Hash(domain.UserID(attacker))
	var appUserID, userIDs string
	var projection []byte
	require.NoError(t, env.webhook.QueryRowContext(t.Context(),
		`SELECT app_user_id, array_to_string(user_ids, ','), projection FROM revenuecat_events WHERE event_id = 'evt-conflict'`).
		Scan(&appUserID, &userIDs, &projection))
	assert.Equal(t, hash, appUserID, "the victim's evidence names the attacker by keyed hash")
	assert.Equal(t, victim, userIDs)
	var stored map[string]any
	require.NoError(t, json.Unmarshal(projection, &stored))
	assert.Equal(t, []any{hash, victim}, stored["aliases"])
	assert.NotContains(t, string(projection), attacker)

	audit := env.auditOf(t, attacker)
	assert.Contains(t, audit, "revoked/pro/account_deletion/")
	assert.Contains(t, audit, "revoked/comp/account_deletion/")
	assert.Contains(t, audit, "granted/comp/comp_cli/redacted", "the operator's reason is redacted")
	assert.NotContains(t, audit, "granted/comp/comp_cli/withholdings QA goldens")
}

// auditOf is userID's audit trail as "action/kind/source/reason", read as
// cc_comp_admin (the only reader the append-only table admits).
func (e webhookEnv) auditOf(t *testing.T, userID string) []string {
	t.Helper()
	tx, err := e.owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback() }()
	_, err = tx.ExecContext(t.Context(), `SET LOCAL ROLE cc_comp_admin`)
	require.NoError(t, err)
	rows, err := tx.QueryContext(t.Context(), `SELECT action || '/' || kind || '/' || source || '/' || coalesce(reason, '')
FROM entitlement_audit WHERE user_id = $1::uuid ORDER BY at, id`, userID)
	require.NoError(t, err)
	defer func() { _ = rows.Close() }()
	var out []string
	for rows.Next() {
		var entry string
		require.NoError(t, rows.Scan(&entry))
		out = append(out, entry)
	}
	require.NoError(t, rows.Err())
	return out
}
