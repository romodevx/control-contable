package usecase

import (
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

func TestSyncUser_GrantsFromAReadTakenOutsideTheTransaction(t *testing.T) {
	env := newSyncEnv(t, testPolicy(), userA)
	ends := t0.Add(30 * 24 * time.Hour)
	env.source.snapshots[userA] = snapshotOf(userA, t0, activeSub(" sub-1 ", ends))

	result, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeSync)

	require.NoError(t, err)
	assert.False(t, env.source.inTx, "the RevenueCat read never runs inside a unit of work (T13)")
	assert.Equal(t, domain.OutcomeProcessed, result.Outcome)
	assert.Equal(t, []domain.ReadPurpose{domain.PurposeSync}, env.source.purposes)
	require.Len(t, result.Users, 1)
	assert.Equal(t, UserChange{User: userA, Applied: true, After: ProState{Held: true, EndsAt: ends}}, result.Users[0])
	assert.Equal(t, []domain.UserID{userA}, env.state.locks, "the user's advisory lock is taken")
	mirror := env.state.mirrors[userA]
	assert.Equal(t, t0, mirror.StateAt, "rc_state_at is the read's sent instant")
	assert.Equal(t, "sub-1", *mirror.SubscriptionID, "F6: the subscription id is trimmed")
	assert.Equal(t, "monthly", *mirror.Period)
	assert.Equal(t, "production", *mirror.Environment)
	assert.Equal(t, "sub-1", env.state.pros[userA].grant.SubscriptionID)
	assert.Equal(t, []string{"granted/" + string(userA)}, env.state.audits)
}

func TestSyncUser_AnOlderReadNeverOverwritesANewerOne(t *testing.T) {
	env := newSyncEnv(t, testPolicy(), userA)
	ends := t0.Add(30 * 24 * time.Hour)
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Second), activeSub("sub-1", ends))
	_, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeWebhook)
	require.NoError(t, err)

	// A read sent earlier (refund not yet visible) answered later must lose.
	env.source.snapshots[userA] = snapshotOf(userA, t0)
	result, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeWebhook)

	require.NoError(t, err)
	require.Len(t, result.Users, 1)
	assert.False(t, result.Users[0].Applied)
	assert.True(t, env.state.pros[userA].grant.EndsAt.Equal(ends), "pro is untouched when the upsert did not apply")
	assert.Equal(t, domain.StateActive, env.state.mirrors[userA].State)
}

func TestSyncUser_RevokesWhenRevenueCatHasNoActiveEntitlement(t *testing.T) {
	env := newSyncEnv(t, testPolicy(), userA)
	env.source.snapshots[userA] = snapshotOf(userA, t0, activeSub("sub-1", t0.Add(time.Hour)))
	_, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeSync)
	require.NoError(t, err)

	refunded := activeSub("sub-1", t0.Add(time.Hour))
	refunded.State, refunded.GivesAccess = domain.StateExpired, false
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Minute), refunded)
	result, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeSweep)

	require.NoError(t, err)
	assert.Equal(t, ProState{}, result.Users[0].After)
	assert.True(t, result.Users[0].Before.Held)
	assert.NotContains(t, env.state.pros, userA)
	assert.Equal(t, domain.StateExpired, env.state.mirrors[userA].State)
	assert.Equal(t, []string{"granted/" + string(userA), "revoked/" + string(userA)}, env.state.audits)
}

// ADR-0019 D2 / M7-2 W3: the multi-user rule runs on every pull, and the conflict is
// recorded and alerted with keyed hashes only.
func TestSyncUser_AliasMergeGrantsNoneAndAlerts(t *testing.T) {
	env := newSyncEnv(t, testPolicy(), userA, userB)
	env.state.pros[userB] = proRow{grant: ProGrant{SubscriptionID: "sub-1", EndsAt: t0.Add(time.Hour)}}
	merged := snapshotOf(userA, t0, activeSub("sub-1", t0.Add(30*24*time.Hour)))
	merged.Aliases = []string{string(userA), "$RCAnonymousID:abc", string(userB)}
	env.source.snapshots[userA] = merged

	result, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeSweep)

	require.NoError(t, err)
	assert.Equal(t, domain.OutcomeConflictMultiUser, result.Outcome)
	assert.Empty(t, env.state.pros, "neither user holds pro")
	assert.Len(t, result.Users, 2)
	logs := env.logs.String()
	assert.Contains(t, logs, `"event":"subscription_alias_conflict"`, "an alertable event (log-match alert, M7-4.5)")
	assert.Contains(t, logs, fakeHasher{}.Hash(userB))
	assert.NotContains(t, logs, string(userA))
	assert.NotContains(t, logs, string(userB))
}

func TestSyncUser_UnknownCustomerWritesNothing(t *testing.T) {
	env := newSyncEnv(t, testPolicy())
	env.source.snapshots[userA] = snapshotOf(userA, t0, activeSub("sub-1", t0.Add(time.Hour)))

	result, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeWebhook)

	require.NoError(t, err)
	assert.Equal(t, domain.OutcomeSkippedUnknownUser, result.Outcome)
	assert.Empty(t, env.state.mirrors)
	assert.Empty(t, env.state.locks)
}

// ADR-0019 D3: a grant that hits the unique pro index re-pulls the current holder
// under the holder's own lock, then retries once; it never overwrites the holder.
func TestSyncUser_HolderConflictRepullsTheHolderThenRetriesOnce(t *testing.T) {
	env := newSyncEnv(t, testPolicy(), userA, userB)
	env.state.pros[userA] = proRow{grant: ProGrant{SubscriptionID: "sub-1", EndsAt: t0.Add(time.Hour)}}
	env.state.mirrors[userA] = Mirror{UserID: userA, State: domain.StateActive, StateAt: t0.Add(-time.Hour)}
	env.source.snapshots[userB] = snapshotOf(userB, t0, activeSub("sub-1", t0.Add(30*24*time.Hour)))
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Second)) // RC moved it away

	result, err := env.syncer.SyncUser(t.Context(), userB, domain.PurposeWebhook)

	require.NoError(t, err)
	assert.Equal(t, []domain.UserID{userB, userA}, env.source.calls, "the holder is re-pulled")
	assert.NotContains(t, env.state.pros, userA)
	assert.Equal(t, "sub-1", env.state.pros[userB].grant.SubscriptionID)
	assert.True(t, result.Users[0].After.Held)
	assert.Equal(t, 1, env.state.conflicts)
}

func TestSyncUser_HolderConflictTwiceLeavesTheGrantPending(t *testing.T) {
	env := newSyncEnv(t, testPolicy(), userA, userB)
	env.state.pros[userA] = proRow{grant: ProGrant{SubscriptionID: "sub-1", EndsAt: t0.Add(time.Hour)}}
	env.state.mirrors[userA] = Mirror{UserID: userA, State: domain.StateActive, StateAt: t0.Add(-time.Hour)}
	both := activeSub("sub-1", t0.Add(30*24*time.Hour))
	env.source.snapshots[userB] = snapshotOf(userB, t0, both)
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Second), both) // RC still says A

	_, err := env.syncer.SyncUser(t.Context(), userB, domain.PurposeWebhook)

	require.ErrorIs(t, err, ErrHolderConflict)
	assert.Equal(t, "sub-1", env.state.pros[userA].grant.SubscriptionID, "never stolen")
	assert.NotContains(t, env.state.pros, userB)
	assert.NotContains(t, env.state.mirrors, userB, "the failed grant rolled its mirror back")
	assert.Equal(t, []domain.UserID{userB, userA}, env.source.calls, "one holder re-pull, no recursion")
	logs := env.logs.String()
	assert.Contains(t, logs, `"event":"subscription_holder_conflict"`, "an alertable event (log-match alert, M7-4.5)")
	assert.NotContains(t, logs, string(userB))
}

// ADR-0019 D7 / M7-2 W1: the sandbox decision is per resolved user.
func TestSyncUser_ProductionSandboxGrantsOnlyAllowlistedUsersForAtMostADay(t *testing.T) {
	policy := testPolicy()
	policy.Production = true
	policy.SandboxAllowlist = []string{fakeHasher{}.Hash(userB)}
	env := newSyncEnv(t, policy, userA, userB)
	sandbox := activeSub("sub-a", t0.Add(30*24*time.Hour))
	sandbox.Environment = "sandbox"
	env.source.snapshots[userA] = snapshotOf(userA, t0, sandbox)
	sandboxB := sandbox
	sandboxB.ID = "sub-b"
	env.source.snapshots[userB] = snapshotOf(userB, t0, sandboxB)

	_, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeSync)
	require.NoError(t, err)
	_, err = env.syncer.SyncUser(t.Context(), userB, domain.PurposeSync)
	require.NoError(t, err)

	assert.NotContains(t, env.state.pros, userA, "off the allowlist: no pro")
	assert.Contains(t, env.logs.String(), `"event":"subscription_sandbox_not_allowlisted"`)
	assert.Equal(t, 1, strings.Count(env.logs.String(), `"event":"subscription_sandbox_active"`), "the allowlisted grant only")
	assert.Contains(t, env.logs.String(), `"event":"subscription_sandbox_active","user_hash":"`+fakeHasher{}.Hash(userB)+`"`)
	require.Contains(t, env.state.pros, userB)
	assert.False(t, env.state.pros[userB].grant.EndsAt.After(t0.Add(domain.MaxSandboxAccess)), "capped at the read + 24 h")
}

func TestSyncUser_OutsideProductionSandboxIsCapped(t *testing.T) {
	env := newSyncEnv(t, testPolicy(), userA)
	sandbox := activeSub("sub-a", t0.Add(30*24*time.Hour))
	sandbox.Environment = "sandbox"
	env.source.snapshots[userA] = snapshotOf(userA, t0, sandbox)

	_, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeSync)

	require.NoError(t, err)
	assert.True(t, env.state.pros[userA].grant.EndsAt.Equal(t0.Add(domain.MaxSandboxAccess)))
	assert.NotContains(t, env.logs.String(), "subscription_sandbox_active", "an alert for production only")
}

func TestSyncUser_UnacceptedEnvironmentNeverGrants(t *testing.T) {
	policy := testPolicy()
	policy.AcceptedEnvironments = []string{"SANDBOX"}
	env := newSyncEnv(t, policy, userA)
	env.source.snapshots[userA] = snapshotOf(userA, t0, activeSub("sub-1", t0.Add(time.Hour)))

	_, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeSync)

	require.NoError(t, err)
	assert.Empty(t, env.state.pros)
	assert.Equal(t, domain.StateNone, env.state.mirrors[userA].State)
}

func TestSyncUser_ReadFailures(t *testing.T) {
	spent := &domain.BudgetSpentError{RetryAfter: time.Second}
	tests := []struct {
		name string
		err  error
		is   error
	}{
		{name: "budget spent stays a budget error", err: spent, is: domain.ErrReadBudgetSpent},
		{name: "an outage is ErrUpstream", err: errors.New("revenuecat upstream returned HTTP 503"), is: ErrUpstream},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			env := newSyncEnv(t, testPolicy(), userA)
			env.source.errs[userA] = tt.err
			_, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeSweep)
			require.ErrorIs(t, err, tt.is)
			assert.Empty(t, env.units.users, "no transaction is opened after a failed read")
		})
	}
}

func TestSyncUser_NullExpiryIsStoredExpiredAndNeverGranted(t *testing.T) {
	env := newSyncEnv(t, testPolicy(), userA)
	lifetime := activeSub("sub-1", t0)
	lifetime.ExpiresAt = nil
	env.source.snapshots[userA] = snapshotOf(userA, t0, lifetime)

	_, err := env.syncer.SyncUser(t.Context(), userA, domain.PurposeSync)

	require.NoError(t, err)
	assert.Empty(t, env.state.pros)
	mirror := env.state.mirrors[userA]
	assert.Equal(t, domain.StateExpired, mirror.State)
	require.NotNil(t, mirror.ExpiresAt, "a non-none row always has an expiry (CHECK)")
	assert.True(t, mirror.ExpiresAt.Equal(t0))
	assert.Contains(t, env.logs.String(), `"level":"ERROR","msg":"subscription_null_expiry","event":"subscription_null_expiry"`, "a store-configuration bug is an alertable error")
}

func TestNewSyncer_RequiresItsPorts(t *testing.T) {
	_, err := NewSyncer(SyncDeps{})
	require.Error(t, err)
	env := newSyncEnv(t, testPolicy())
	_, err = NewSyncer(SyncDeps{
		Source: env.source, Units: env.units, System: env.units, Directory: env.directory, State: env.state, Hasher: fakeHasher{},
	})
	require.Error(t, err, "the policy is required")
}

func TestMirrorOf_BoundsTheManagementURL(t *testing.T) {
	long := "https://apps.apple.com/" + string(make([]byte, maxManagementURL))
	ends := t0.Add(time.Hour)
	plan := domain.Plan{State: domain.StateActive, ProductID: "p", Store: "play_store", Environment: "PRODUCTION", ExpiresAt: &ends, ManagementURL: &long}

	m := mirrorOf(userA, plan, t0)

	assert.Nil(t, m.ManagementURL)
	assert.Equal(t, "production", *m.Environment)
	assert.Nil(t, mirrorOf(userA, domain.Plan{State: domain.StateActive, Environment: "staging", ExpiresAt: &ends}, t0).Environment)
}
