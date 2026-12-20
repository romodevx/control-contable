//go:build integration

package main

import (
	"bytes"
	"database/sql"
	"log/slog"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/rcfake"
)

const subscriptionUser = "0199d4a2-0000-7000-8000-000000000d01"

// The reconcile job as the worker wires it, over Postgres and the dev RevenueCat fake:
// ids from the cc_worker definers, the read spending the shared budget through
// cc_worker's grants, the write through cc_webhook. A pro grant whose webhook was
// lost (RC says active; we hold nothing) is caught by the near-expiry or the sweep
// read; here the user's trial is near its end, so the near-expiry step pulls them.
func TestSubscriptionsReconcile_asWiredOverPostgres(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app, workerDB, owner, webhook := db.Connect(t, pgtest.RoleApp), db.Connect(t, pgtest.RoleWorker),
		db.Connect(t, pgtest.RoleOwner), db.Connect(t, pgtest.RoleWebhook)
	_, err := owner.ExecContext(t.Context(), "UPDATE feature_flags SET enabled = true")
	require.NoError(t, err)
	seedAsUser(t, app, subscriptionUser, seedUserSQL, subscriptionUser)
	seedAsUser(t, app, subscriptionUser, seedUsageSQL, subscriptionUser)
	seedAsUser(t, app, subscriptionUser, seedTrialSQL, subscriptionUser)
	syncedNearExpiry(t, webhook)

	fake := rcfake.New()
	server := httptest.NewServer(fake)
	t.Cleanup(server.Close)
	ends := time.Now().Add(30 * 24 * time.Hour)
	fake.SetCustomer(rcfake.Customer{ID: subscriptionUser, Aliases: []string{subscriptionUser}, Subscriptions: []rcfake.FakeSubscription{{
		ID: "sub_d01", OriginalCustomerID: subscriptionUser, ProductID: "cc_pro_monthly", EntitlementLookupKey: "pro",
		Store: "app_store", Environment: "sandbox", Status: "active", GivesAccess: true, EndsAt: &ends, WillRenew: true,
	}}})

	var logs bytes.Buffer
	units, err := pgdb.NewTxManager(workerDB)
	require.NoError(t, err)
	job, err := newSubscriptionsReconcileJob(units, jobWiring{
		pool: workerDB, subscriptionPool: webhook, logger: slog.New(slog.NewJSONHandler(&logs, nil)),
		env: config.EnvDev, now: clock.NewSystem(), subscriptions: config.Subscriptions{
			Enabled: true, Mode: "fake", FakeBaseURL: server.URL, ProjectID: rcfake.DefaultProjectID,
			EntitlementID: "pro", ProductPeriods: map[string]string{"cc_pro_monthly": "monthly"},
			AcceptedEnvironments: []string{"SANDBOX"},
		},
	})
	require.NoError(t, err)

	require.NoError(t, job.job.Run(t.Context()))

	var got time.Time
	require.NoError(t, pgtest.AsUser(t.Context(), webhook, subscriptionUser, func(tx *sql.Tx) error {
		return tx.QueryRowContext(t.Context(), `SELECT ends_at FROM entitlements WHERE user_id = $1 AND kind = 'pro'`, subscriptionUser).Scan(&got)
	}), logs.String())
	assert.WithinDuration(t, time.Now().Add(24*time.Hour), got, time.Minute, "sandbox access is capped at 24 h (D7)")
	assert.NotContains(t, logs.String(), subscriptionUser)
}

// syncedNearExpiry stores a mirror row whose access ends within the 6 h horizon, as an
// earlier sync would have (the definer lists only users with a mirror row).
func syncedNearExpiry(t *testing.T, webhook *sql.DB) {
	t.Helper()
	require.NoError(t, pgtest.AsUser(t.Context(), webhook, subscriptionUser, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), `INSERT INTO subscriptions (user_id, state, rc_state_at, expires_at, last_full_read_at)
VALUES ($1, 'active', now() - interval '1 day', now() + interval '1 hour', now() - interval '1 day')`, subscriptionUser)
		return err
	}))
}
