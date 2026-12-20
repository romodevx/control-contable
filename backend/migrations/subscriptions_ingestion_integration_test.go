//go:build integration

package migrations_test

import (
	"database/sql"
	"slices"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

// M7-3 (PLAN-subscriptions M7-3.2 / M7-3.4, security review M7-1 F5 / F6): the definers
// the ingestion path needs and the DB-side projection allowlist.

const (
	existingUsersSQL = "SELECT array_to_string(subscription_existing_users($1::uuid[]), ',')"
	proHolderSQL     = "SELECT COALESCE(subscription_pro_holder($1)::text, '')"
	sweepStatsSQL    = "SELECT active, COALESCE(oldest_read_at::text, '') FROM subscription_sweep_stats()"
	insertProjection = `INSERT INTO revenuecat_events
		(event_id, type, environment, app_user_id, event_at, projection, body_sha256)
		VALUES ($1, 'RENEWAL', 'SANDBOX', 'x', now(), $2::jsonb, decode(repeat('ab', 32), 'hex'))`
)

// cc_webhook learns which of a pulled customer's ids are our users (ADR-0019 D2 multi-user
// rule) without any read grant on users; no other runtime role may call it.
func TestSubscriptionsIngestion_ExistingUsersDefiner(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedUsers(t, db.Connect(t, pgtest.RoleApp), userA, userB)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	unknown := "0190f2a4-7c1e-7b3a-9d2e-000000000099"

	var got string
	require.NoError(t, webhook.QueryRowContext(t.Context(), existingUsersSQL, "{"+userB+","+unknown+","+userA+"}").Scan(&got))
	assert.Equal(t, strings.Join(sortedIDs(userA, userB), ","), got, "only existing users, sorted")

	tooMany := "{" + strings.TrimSuffix(strings.Repeat(userA+",", 101), ",") + "}"
	_, err := webhook.ExecContext(t.Context(), existingUsersSQL, tooMany)
	require.Error(t, err, "more than 100 ids is refused")

	for _, role := range []pgtest.Role{pgtest.RoleApp, pgtest.RoleWorker} {
		_, err := db.Connect(t, role).ExecContext(t.Context(), existingUsersSQL, "{"+userA+"}")
		requireSQLState(t, err, sqlstateInsufficientPrivilege)
	}
}

// A grant that hits the unique pro index re-pulls the current holder (ADR-0019 D3); the
// holder is found through a definer because RLS hides other users' entitlements.
func TestSubscriptionsIngestion_ProHolderDefiner(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedUsers(t, db.Connect(t, pgtest.RoleApp), userA, userB)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	seedAs(t, webhook, userA, insertProSQL)

	var holder string
	require.NoError(t, webhook.QueryRowContext(t.Context(), proHolderSQL, "GPA."+userA).Scan(&holder))
	assert.Equal(t, userA, holder)
	require.NoError(t, webhook.QueryRowContext(t.Context(), proHolderSQL, "GPA.nobody").Scan(&holder))
	assert.Empty(t, holder)

	for _, role := range []pgtest.Role{pgtest.RoleApp, pgtest.RoleWorker} {
		_, err := db.Connect(t, role).ExecContext(t.Context(), proHolderSQL, "GPA."+userA)
		requireSQLState(t, err, sqlstateInsufficientPrivilege)
	}
}

// The daily sweep paces itself on the active pro count and reports its lag (ADR-0019 D2 d).
func TestSubscriptionsIngestion_SweepStats(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedUsers(t, db.Connect(t, pgtest.RoleApp), userA, userB)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	worker := db.Connect(t, pgtest.RoleWorker)
	const active = `INSERT INTO subscriptions (user_id, state, product_id, store, environment, expires_at, rc_state_at, last_full_read_at)
		VALUES ($1::uuid, 'active', 'cc_monthly', 'app_store', 'production', now() + interval '20 days', now(), $2::timestamptz)`
	reads := map[string]string{userA: "2026-12-18T10:00:00Z", userB: "2026-12-19T10:00:00Z"}
	for id, at := range reads {
		require.NoError(t, pgtest.AsUser(t.Context(), webhook, id, func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), active, id, at)
			return err
		}))
		seedAs(t, webhook, id, insertProSQL)
	}

	var count int
	var oldest string
	require.NoError(t, worker.QueryRowContext(t.Context(), sweepStatsSQL).Scan(&count, &oldest))
	assert.Equal(t, 2, count)
	assert.True(t, strings.HasPrefix(oldest, "2026-12-18 10:00:00"), "oldest read %q", oldest)

	for _, role := range []pgtest.Role{pgtest.RoleApp, pgtest.RoleWebhook} {
		_, err := db.Connect(t, role).ExecContext(t.Context(), sweepStatsSQL)
		requireSQLState(t, err, sqlstateInsufficientPrivilege)
	}
}

// F5: a Go regression cannot persist a field outside the ADR-0019 D4 allowlist.
func TestSubscriptionsIngestion_ProjectionKeysAreAllowlisted(t *testing.T) {
	db := pgtest.NewDatabase(t)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	_, err := webhook.ExecContext(t.Context(), insertProjection, "ok", `{"id":"ok","type":"RENEWAL","aliases":["a"],"store":"APP_STORE"}`)
	require.NoError(t, err)
	for name, projection := range map[string]string{
		"dropped field":    `{"id":"x","country_code":"MX"}`,
		"unknown field":    `{"id":"x","subscriber_attributes":{}}`,
		"not an object":    `["id"]`,
		"price":            `{"price":9.99}`,
		"transaction id":   `{"transaction_id":"t"}`,
		"offering context": `{"presented_offering_context":{}}`,
	} {
		_, err := webhook.ExecContext(t.Context(), insertProjection, "bad-"+strings.ReplaceAll(name, " ", "-"), projection)
		requireSQLState(t, err, sqlstateCheckViolation)
	}
}

// F6: a pro entitlement's RevenueCat subscription id is stored trimmed, so whitespace
// variants can never make two holders of one subscription.
func TestSubscriptionsIngestion_ProSubscriptionIDIsTrimmed(t *testing.T) {
	db := pgtest.NewDatabase(t)
	seedUsers(t, db.Connect(t, pgtest.RoleApp), userA)
	webhook := db.Connect(t, pgtest.RoleWebhook)
	const padded = `INSERT INTO entitlements (user_id, kind, source, starts_at, ends_at, rc_product_id, rc_original_transaction_id)
		VALUES ($1, 'pro', 'revenuecat', now(), now() + interval '1 month', 'cc_monthly', ' GPA.padded ')`
	_, err := execAsUser(t, webhook, userA, padded, userA)
	requireSQLState(t, err, sqlstateCheckViolation)
}

func sortedIDs(ids ...string) []string { return slices.Sorted(slices.Values(ids)) }
