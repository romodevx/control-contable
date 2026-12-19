package domain

import (
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestSandboxAccessFor(t *testing.T) {
	tests := []struct {
		name        string
		production  bool
		allowlisted bool
		want        SandboxAccess
	}{
		{name: "production user off the allowlist never gets sandbox pro", production: true, want: SandboxDenied},
		{name: "production allowlisted reviewer gets the capped grant", production: true, allowlisted: true, want: SandboxCapped},
		{name: "outside production sandbox is capped", want: SandboxCapped},
		{name: "outside production allowlist is irrelevant", allowlisted: true, want: SandboxCapped},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			require.Equal(t, tt.want, SandboxAccessFor(tt.production, tt.allowlisted))
		})
	}
}

func TestMapSnapshotSandboxPolicy(t *testing.T) {
	now := time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)
	expires := now.Add(30 * 24 * time.Hour)
	soon := now.Add(time.Hour)
	tests := []struct {
		name       string
		cfg        MappingConfig
		expiry     *time.Time
		wantPro    bool
		wantState  PlanState
		wantExpiry *time.Time
	}{
		{name: "zero-value policy denies sandbox (fail closed)", cfg: MappingConfig{}, expiry: &expires, wantState: StateNone},
		{name: "denied policy never grants", cfg: MappingConfig{Sandbox: SandboxDenied}, expiry: &expires, wantState: StateNone},
		{name: "unset cap defaults to 24 hours", cfg: MappingConfig{Sandbox: SandboxCapped}, expiry: &expires, wantPro: true, wantState: StateActive, wantExpiry: ptrTime(now.Add(24 * time.Hour))},
		{name: "zero cap still caps at 24 hours", cfg: MappingConfig{Sandbox: SandboxCapped, SandboxCap: 0}, expiry: &expires, wantPro: true, wantState: StateActive, wantExpiry: ptrTime(now.Add(24 * time.Hour))},
		{name: "negative cap still caps at 24 hours", cfg: MappingConfig{Sandbox: SandboxCapped, SandboxCap: -time.Hour}, expiry: &expires, wantPro: true, wantState: StateActive, wantExpiry: ptrTime(now.Add(24 * time.Hour))},
		{name: "a cap above 24 hours is clamped", cfg: MappingConfig{Sandbox: SandboxCapped, SandboxCap: 72 * time.Hour}, expiry: &expires, wantPro: true, wantState: StateActive, wantExpiry: ptrTime(now.Add(24 * time.Hour))},
		{name: "a shorter cap is honoured", cfg: MappingConfig{Sandbox: SandboxCapped, SandboxCap: 2 * time.Hour}, expiry: &expires, wantPro: true, wantState: StateActive, wantExpiry: ptrTime(now.Add(2 * time.Hour))},
		{name: "an earlier store expiry wins over the cap", cfg: MappingConfig{Sandbox: SandboxCapped}, expiry: &soon, wantPro: true, wantState: StateActive, wantExpiry: &soon},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			tt.cfg.EntitlementKey = "pro"
			tt.cfg.AcceptedEnvironments = []string{"SANDBOX", "PRODUCTION"}
			plan := MapSnapshot(snapshot("active", "app_store", "sandbox", tt.expiry), tt.cfg)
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

func TestMapSnapshotSandboxPolicyDoesNotAffectProduction(t *testing.T) {
	expires := time.Date(2027, 1, 19, 12, 0, 0, 0, time.UTC)
	plan := MapSnapshot(snapshot("active", "app_store", "production", &expires), MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"PRODUCTION", "SANDBOX"}, Sandbox: SandboxDenied})
	require.True(t, plan.GrantsPro)
	require.Equal(t, expires, *plan.ExpiresAt)
}

func TestMapSnapshotMatchesEntitlementByLookupKeyOnly(t *testing.T) {
	expires := time.Date(2027, 1, 19, 12, 0, 0, 0, time.UTC)
	s := snapshot("active", "app_store", "production", &expires)
	s.Subscriptions[0].EntitlementKeys = []string{"entla1b2c3d4e5"}
	plan := MapSnapshot(s, MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"PRODUCTION"}})
	require.Equal(t, StateNone, plan.State, "an opaque RC entitlement id must not match the configured lookup_key")
}

func TestDecidePull(t *testing.T) {
	first := UserID("11111111-1111-4111-8111-111111111111")
	second := UserID("22222222-2222-4222-8222-222222222222")
	now := time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)
	expires := now.Add(30 * 24 * time.Hour)
	paying := func(customer string, aliases ...string) Snapshot {
		s := snapshot("active", "app_store", "production", &expires)
		s.CustomerID = customer
		s.Aliases = aliases
		return s
	}
	cfg := MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"PRODUCTION"}}
	tests := []struct {
		name        string
		snapshot    Snapshot
		existing    []UserID
		wantOutcome EventOutcome
		wantPro     bool
		wantActions []UserAction
	}{
		{name: "one user grants", snapshot: paying(string(first), string(first)), existing: []UserID{first}, wantOutcome: OutcomeProcessed, wantPro: true, wantActions: []UserAction{{UserID: first, Grant: true}}},
		{name: "merged customer grants none and revokes both", snapshot: paying(string(first), string(first), string(second)), existing: []UserID{first, second}, wantOutcome: OutcomeConflictMultiUser, wantActions: []UserAction{{UserID: first}, {UserID: second}}},
		{name: "alias only names another user: still a conflict", snapshot: paying(string(second), string(first)), existing: []UserID{first, second}, wantOutcome: OutcomeConflictMultiUser, wantActions: []UserAction{{UserID: first}, {UserID: second}}},
		{name: "aliases that are not users do not conflict", snapshot: paying(string(first), "$RCAnonymousID:abc", "33333333-3333-4333-8333-333333333333"), existing: []UserID{first}, wantOutcome: OutcomeProcessed, wantPro: true, wantActions: []UserAction{{UserID: first, Grant: true}}},
		{name: "no paying subscription revokes the single user", snapshot: Snapshot{CustomerID: string(first), ReadAt: now}, existing: []UserID{first}, wantOutcome: OutcomeProcessed, wantActions: []UserAction{{UserID: first}}},
		{name: "anonymous customer is skipped", snapshot: paying("$RCAnonymousID:abc"), wantOutcome: OutcomeSkippedAnonymous},
		{name: "unknown user is skipped", snapshot: paying(string(first)), wantOutcome: OutcomeSkippedUnknownUser},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			decision := DecidePull(tt.snapshot, tt.existing, cfg)
			require.Equal(t, tt.wantOutcome, decision.Outcome)
			require.Equal(t, tt.wantPro, decision.Plan.GrantsPro)
			require.Equal(t, tt.wantActions, decision.Actions)
			for _, action := range decision.Actions {
				if tt.wantOutcome == OutcomeConflictMultiUser {
					require.False(t, action.Grant, "a conflict never grants")
				}
			}
		})
	}
}

func TestResolveUsersTransfers(t *testing.T) {
	first := UserID("11111111-1111-4111-8111-111111111111")
	second := UserID("22222222-2222-4222-8222-222222222222")
	third := UserID("33333333-3333-4333-8333-333333333333")
	all := []UserID{first, second, third}
	tests := []struct {
		name        string
		input       UserSetInput
		wantOutcome EventOutcome
		wantActions []UserAction
	}{
		{name: "single transfer revokes source then grants destination", input: UserSetInput{AppUserID: string(second), TransferredFrom: []string{string(first)}, TransferredTo: []string{string(second)}, ExistingUsers: all}, wantOutcome: OutcomeProcessed, wantActions: []UserAction{{UserID: first}, {UserID: second, Grant: true}}},
		{name: "transfer to two users grants none", input: UserSetInput{AppUserID: string(second), TransferredFrom: []string{string(first)}, TransferredTo: []string{string(second), string(third)}, ExistingUsers: all}, wantOutcome: OutcomeConflictMultiUser, wantActions: []UserAction{{UserID: first}, {UserID: second}, {UserID: third}}},
		{name: "identity set naming another user on a transfer is a conflict", input: UserSetInput{AppUserID: string(second), Aliases: []string{string(third)}, TransferredFrom: []string{string(first)}, TransferredTo: []string{string(second)}, ExistingUsers: all}, wantOutcome: OutcomeConflictMultiUser, wantActions: []UserAction{{UserID: first}, {UserID: second}, {UserID: third}}},
		{name: "transfer source in the identity set is not a recipient", input: UserSetInput{AppUserID: string(second), OriginalAppUserID: string(first), TransferredFrom: []string{string(first)}, TransferredTo: []string{string(second)}, ExistingUsers: all}, wantOutcome: OutcomeProcessed, wantActions: []UserAction{{UserID: first}, {UserID: second, Grant: true}}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			result := ResolveUsers(tt.input)
			require.Equal(t, tt.wantOutcome, result.Outcome)
			require.Equal(t, tt.wantActions, result.Actions)
		})
	}
}
