//go:build integration

package rcv2_test

import (
	"bytes"
	"database/sql"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/rcv2"
)

// budgetSecret is a made-up 32-byte key, not a credential. Every role must use the
// same secret so that they spend from one bucket.
var budgetSecret = bytes.Repeat([]byte{0x3c}, 32)

func sharedBudget(t *testing.T, pool *sql.DB) *rcv2.SharedBudget {
	t.Helper()
	at := time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)
	store, err := ratelimitpg.NewStore(pool, budgetSecret, func() time.Time { return at })
	require.NoError(t, err)
	return rcv2.NewSharedBudget(store)
}

// TestSharedBudgetEachRoleTakesFromItsShare proves the D8 grants: the API (cc_app),
// the worker (cc_worker) and webhook processing (cc_webhook) each spend from their
// own share, and no role can spend a share it does not own.
func TestSharedBudgetEachRoleTakesFromItsShare(t *testing.T) {
	db := pgtest.NewDatabase(t)
	tests := []struct {
		role    pgtest.Role
		allowed []rcv2.Purpose
		denied  []rcv2.Purpose
	}{
		{role: pgtest.RoleApp, allowed: []rcv2.Purpose{rcv2.PurposeSync, rcv2.PurposeWebhook}},
		{role: pgtest.RoleWorker, allowed: []rcv2.Purpose{rcv2.PurposeSweep, rcv2.PurposeReconcile}, denied: []rcv2.Purpose{rcv2.PurposeSync}},
		{role: pgtest.RoleWebhook, allowed: []rcv2.Purpose{rcv2.PurposeWebhook}, denied: []rcv2.Purpose{rcv2.PurposeSync, rcv2.PurposeSweep}},
	}
	for _, tt := range tests {
		t.Run(string(tt.role), func(t *testing.T) {
			budget := sharedBudget(t, db.Connect(t, tt.role))
			for _, purpose := range tt.allowed {
				allowed, _, err := budget.Take(t.Context(), purpose)
				require.NoErrorf(t, err, "%s must be able to take from the %s share", tt.role, purpose)
				require.True(t, allowed)
			}
			for _, purpose := range tt.denied {
				_, _, err := budget.Take(t.Context(), purpose)
				require.Errorf(t, err, "%s must not spend the %s share", tt.role, purpose)
			}
		})
	}
}

// TestSharedBudgetIsOneBucketAcrossRoles: the reserved share spent by webhook
// processing is the same share the worker's reconcile draws from.
func TestSharedBudgetIsOneBucketAcrossRoles(t *testing.T) {
	db := pgtest.NewDatabase(t)
	webhook := sharedBudget(t, db.Connect(t, pgtest.RoleWebhook))
	worker := sharedBudget(t, db.Connect(t, pgtest.RoleWorker))
	reserved := rcv2.SharedBudgetPolicies()["reserved"].Burst
	for i := range reserved {
		allowed, _, err := webhook.Take(t.Context(), rcv2.PurposeWebhook)
		require.NoError(t, err)
		require.Truef(t, allowed, "webhook take %d", i+1)
	}
	allowed, wait, err := worker.Take(t.Context(), rcv2.PurposeReconcile)
	require.NoError(t, err)
	require.False(t, allowed, "the reserved share is shared by webhook and reconcile")
	require.Positive(t, wait)
	allowed, _, err = worker.Take(t.Context(), rcv2.PurposeSweep)
	require.NoError(t, err)
	require.True(t, allowed, "the sweep share is separate")
}

// TestBudgetStoreIsSharedWithoutAnySecret: the API (cc_app) and the worker (cc_worker)
// build their budget stores with NewBudgetStore, which needs no process secret (the
// worker has no email pepper), and still spend from one reserved share.
func TestBudgetStoreIsSharedWithoutAnySecret(t *testing.T) {
	db := pgtest.NewDatabase(t)
	at := time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)
	clock := func() time.Time { return at }
	apiStore, err := rcv2.NewBudgetStore(db.Connect(t, pgtest.RoleApp), clock)
	require.NoError(t, err)
	workerStore, err := rcv2.NewBudgetStore(db.Connect(t, pgtest.RoleWorker), clock)
	require.NoError(t, err)
	api, worker := rcv2.NewSharedBudget(apiStore), rcv2.NewSharedBudget(workerStore)
	for i := range rcv2.SharedBudgetPolicies()["reserved"].Burst {
		allowed, _, err := api.Take(t.Context(), rcv2.PurposeWebhook)
		require.NoError(t, err)
		require.Truef(t, allowed, "api take %d", i+1)
	}
	allowed, _, err := worker.Take(t.Context(), rcv2.PurposeReconcile)
	require.NoError(t, err)
	require.False(t, allowed, "one reserved share across processes")
}
