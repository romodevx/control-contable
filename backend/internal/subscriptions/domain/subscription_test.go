package domain

import (
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestMapSnapshot(t *testing.T) {
	now := time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)
	expires := now.Add(48 * time.Hour)
	graceEnds := now.Add(12 * time.Hour)
	periodEnded := now.Add(-2 * time.Hour)
	tests := []struct {
		name       string
		snapshot   Snapshot
		wantState  PlanState
		wantPro    bool
		wantExpiry *time.Time
	}{
		{name: "active app store", snapshot: snapshot("active", "app_store", "production", &expires), wantState: StateActive, wantPro: true, wantExpiry: &expires},
		{name: "grace past ends_at grants until the entitlement grace deadline", snapshot: snapshotWithGrace("grace_period", "play_store", "production", &periodEnded, &graceEnds), wantState: StateGracePeriod, wantPro: true, wantExpiry: &graceEnds},
		{name: "grace past ends_at without a grace deadline fails closed", snapshot: snapshot("grace_period", "app_store", "production", &periodEnded), wantState: StateExpired, wantExpiry: &periodEnded},
		{name: "grace deadline is bounded past ends_at", snapshot: snapshotWithGrace("grace_period", "app_store", "production", &periodEnded, ptrTime(periodEnded.Add(90*24*time.Hour))), wantState: StateGracePeriod, wantPro: true, wantExpiry: ptrTime(periodEnded.Add(MaxGraceAfterPeriodEnd))},
		{name: "grace deadline ignored without gives_access", snapshot: withoutAccess(snapshotWithGrace("grace_period", "play_store", "production", &periodEnded, &graceEnds)), wantState: StateExpired, wantExpiry: &periodEnded},
		{name: "grace with a future ends_at grants until ends_at", snapshot: snapshot("grace_period", "play_store", "production", &expires), wantState: StateGracePeriod, wantPro: true, wantExpiry: &expires},
		{name: "unknown status with gives_access fails closed", snapshot: snapshot("expired", "app_store", "production", &expires, withAccess), wantState: StateExpired, wantExpiry: &expires},
		{name: "billing retry does not grant", snapshot: snapshot("billing_retry", "app_store", "production", &expires), wantState: StateBillingRetry, wantExpiry: &expires},
		{name: "paused does not grant", snapshot: snapshot("paused", "play_store", "production", &expires), wantState: StatePaused, wantExpiry: &expires},
		{name: "expired does not grant", snapshot: snapshot("expired", "app_store", "production", &expires), wantState: StateExpired, wantExpiry: &expires},
		{name: "refund has no entitlement", snapshot: Snapshot{CustomerID: "customer", ReadAt: now}, wantState: StateNone},
		{name: "null expiry fails closed", snapshot: snapshot("active", "app_store", "production", nil), wantState: StateExpired},
		{name: "indefinite pause remains visible without access", snapshot: snapshot("paused", "play_store", "production", nil), wantState: StatePaused},
		{name: "unsupported store fails closed", snapshot: snapshot("active", "stripe", "production", &expires), wantState: StateNone},
		{name: "mapped product period is available", snapshot: snapshot("active", "app_store", "production", &expires), wantState: StateActive, wantPro: true, wantExpiry: &expires},
		{name: "sandbox access capped at 24 hours", snapshot: snapshot("active", "app_store", "sandbox", &expires), wantState: StateActive, wantPro: true, wantExpiry: ptrTime(now.Add(24 * time.Hour))},
		{name: "unsupported environment fails closed", snapshot: snapshot("active", "app_store", "untrusted", &expires), wantState: StateNone},
		{name: "pending product change does not change current product", snapshot: snapshot("active", "play_store", "production", &expires), wantState: StateActive, wantPro: true, wantExpiry: &expires},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			plan := MapSnapshot(tt.snapshot, MappingConfig{EntitlementKey: "pro", ProductPeriods: map[string]string{"monthly": "monthly"}, AcceptedEnvironments: []string{"production", "sandbox"}, Sandbox: SandboxCapped})
			require.Equal(t, tt.wantState, plan.State)
			require.Equal(t, tt.wantPro, plan.GrantsPro)
			if tt.wantExpiry == nil {
				require.Nil(t, plan.ExpiresAt)
				return
			}
			require.Equal(t, *tt.wantExpiry, *plan.ExpiresAt)
		})
	}
}

func TestMapSnapshotWithSubscriptionsFromBothStores(t *testing.T) {
	now := time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)
	expired := now.Add(-time.Hour)
	active := now.Add(24 * time.Hour)
	snapshot := Snapshot{ReadAt: now, Subscriptions: []Subscription{
		{ID: "old", ProductID: "old", EntitlementKeys: []string{"pro"}, Store: "app_store", Environment: "production", State: StateExpired, ExpiresAt: &expired},
		{ID: "current", ProductID: "monthly", EntitlementKeys: []string{"pro"}, Store: "play_store", Environment: "production", State: StateActive, GivesAccess: true, ExpiresAt: &active},
	}}
	plan := MapSnapshot(snapshot, MappingConfig{EntitlementKey: "pro", ProductPeriods: map[string]string{"monthly": "monthly"}, AcceptedEnvironments: []string{"production"}, Sandbox: SandboxCapped})
	require.Equal(t, "current", plan.SubscriptionID)
	require.True(t, plan.GrantsPro)
}

func TestMapSnapshotKeepsCurrentProductDuringPendingChange(t *testing.T) {
	now := time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)
	expires := now.Add(24 * time.Hour)
	snapshot := snapshot("active", "app_store", "production", &expires)
	snapshot.Subscriptions[0].ProductChangeID = "yearly-product"
	plan := MapSnapshot(snapshot, MappingConfig{EntitlementKey: "pro", ProductPeriods: map[string]string{"monthly": "monthly", "yearly-product": "yearly"}, AcceptedEnvironments: []string{"production"}, Sandbox: SandboxCapped})
	require.Equal(t, "monthly", plan.ProductID)
	require.Equal(t, "monthly", *plan.Period)
}

func TestMapSnapshotUnknownProductHasNoPeriod(t *testing.T) {
	expires := time.Date(2026, 12, 20, 12, 0, 0, 0, time.UTC)
	snapshot := snapshot("active", "play_store", "production", &expires)
	snapshot.Subscriptions[0].ProductID = "future-product"
	plan := MapSnapshot(snapshot, MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"production"}, Sandbox: SandboxCapped})
	require.Equal(t, "future-product", plan.ProductID)
	require.Nil(t, plan.Period)
	require.True(t, plan.GrantsPro)
}

func TestResolveUsers(t *testing.T) {
	first := UserID("11111111-1111-4111-8111-111111111111")
	second := UserID("22222222-2222-4222-8222-222222222222")
	outsider := UserID("33333333-3333-4333-8333-333333333333")
	tests := []struct {
		name        string
		input       UserSetInput
		wantOutcome EventOutcome
		wantUsers   []UserID
		wantOrder   []UserAction
	}{
		{name: "deduplicates ids aliases and transfers", input: UserSetInput{AppUserID: string(first), OriginalAppUserID: string(second), Aliases: []string{string(first), "anonymous"}, TransferredFrom: []string{string(second)}, TransferredTo: []string{string(first)}, ExistingUsers: []UserID{first, second}}, wantOutcome: OutcomeProcessed, wantUsers: []UserID{first, second}, wantOrder: []UserAction{{UserID: second, Grant: false}, {UserID: first, Grant: true}}},
		{name: "multi user conflict revokes all and grants none", input: UserSetInput{AppUserID: string(first), Aliases: []string{string(second)}, ExistingUsers: []UserID{first, second}}, wantOutcome: OutcomeConflictMultiUser, wantUsers: []UserID{first, second}, wantOrder: []UserAction{{UserID: first, Grant: false}, {UserID: second, Grant: false}}},
		{name: "anonymous ids skipped", input: UserSetInput{AppUserID: "\u24c2anonymous"}, wantOutcome: OutcomeSkippedAnonymous},
		{name: "unknown UUID skipped", input: UserSetInput{AppUserID: string(outsider)}, wantOutcome: OutcomeSkippedUnknownUser},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			result := ResolveUsers(tt.input)
			require.Equal(t, tt.wantOutcome, result.Outcome)
			require.ElementsMatch(t, tt.wantUsers, result.UserIDs)
			if tt.wantOutcome == OutcomeConflictMultiUser {
				require.ElementsMatch(t, tt.wantOrder, result.Actions)
			} else {
				require.Equal(t, tt.wantOrder, result.Actions)
			}
		})
	}
}

func TestEventOutcomeAndSuperseded(t *testing.T) {
	current := time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)
	earlier := current.Add(-6 * time.Minute)
	justRecent := current.Add(-4 * time.Minute)
	require.Equal(t, OutcomeSuperseded, EventOutcomeFor(Event{Type: "RENEWAL", Environment: "PRODUCTION", EventAt: earlier}, []string{"PRODUCTION"}, current))
	require.Equal(t, OutcomeProcessed, EventOutcomeFor(Event{Type: "RENEWAL", Environment: "PRODUCTION", EventAt: justRecent}, []string{"PRODUCTION"}, current))
	require.Equal(t, OutcomeSkippedTest, EventOutcomeFor(Event{Type: "TEST"}, nil, current))
	require.Equal(t, OutcomeSkippedEnvironment, EventOutcomeFor(Event{Type: "RENEWAL", Environment: "PRODUCTION"}, []string{"SANDBOX"}, current))
}

func snapshot(state, store, environment string, expiry *time.Time, options ...func(*Subscription)) Snapshot {
	s := Snapshot{CustomerID: "customer", ReadAt: time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC), Subscriptions: []Subscription{{ID: "sub", ProductID: "monthly", EntitlementKeys: []string{"pro"}, Store: store, Environment: environment, State: PlanState(state), GivesAccess: state == "active" || state == "grace_period", ExpiresAt: expiry}}}
	for _, option := range options {
		option(&s.Subscriptions[0])
	}
	return s
}

func withAccess(s *Subscription) { s.GivesAccess = true }

func withoutAccess(s Snapshot) Snapshot {
	s.Subscriptions[0].GivesAccess = false
	return s
}

func snapshotWithGrace(state, store, environment string, expiry, grace *time.Time) Snapshot {
	s := snapshot(state, store, environment, expiry)
	s.Subscriptions[0].GracePeriodExpiresAt = grace
	return s
}

func ptrTime(t time.Time) *time.Time { return &t }
