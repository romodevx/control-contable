package rcv2_test

import (
	"context"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/rcfake"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/rcv2"
)

const (
	firstUser  = "11111111-1111-4111-8111-111111111111"
	secondUser = "22222222-2222-4222-8222-222222222222"
)

type allowAll struct{}

func (allowAll) Take(context.Context, rcv2.Purpose) (bool, time.Duration, error) { return true, 0, nil }

// devClient reaches rcfake through the dev-only base-URL seam, exactly as compose will.
func devClient(t *testing.T, fake *rcfake.Fake) *rcv2.Client {
	t.Helper()
	server := httptest.NewServer(fake)
	t.Cleanup(server.Close)
	client, err := rcv2.NewDevClient("dev", server.URL, "dev-key", "proj", allowAll{})
	require.NoError(t, err)
	return client
}

func payingCustomer(id string) rcfake.Customer {
	ends := time.Now().Add(30 * 24 * time.Hour)
	return rcfake.Customer{ID: id, Subscriptions: []rcfake.FakeSubscription{{
		ID: "sub-" + id[:8], OriginalCustomerID: id, ProductID: "cc_pro_monthly", EntitlementLookupKey: "pro",
		Store: "app_store", Environment: "production", Status: "active", GivesAccess: true, EndsAt: &ends, WillRenew: true,
	}}}
}

func TestFakeServesOpaqueEntitlementIDsAndTheClientMatchesLookupKey(t *testing.T) {
	fake := rcfake.New()
	fake.SetCustomer(payingCustomer(firstUser))
	snapshot, err := devClient(t, fake).GetSnapshot(context.Background(), firstUser, rcv2.PurposeSync)
	require.NoError(t, err)
	require.Equal(t, []string{"pro"}, snapshot.Subscriptions[0].EntitlementKeys)
	require.True(t, strings.HasPrefix(rcfake.EntitlementID("pro"), "entl"))
	require.NotEqual(t, "pro", rcfake.EntitlementID("pro"))
	cfg := domain.MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"PRODUCTION"}}
	decision := domain.DecidePull(snapshot, []domain.UserID{firstUser}, cfg)
	require.True(t, decision.Plan.GrantsPro)
}

func TestMergedCustomerGrantsNoneOnSyncAndSweepPulls(t *testing.T) {
	for _, purpose := range []rcv2.Purpose{rcv2.PurposeSync, rcv2.PurposeSweep, rcv2.PurposeReconcile, rcv2.PurposeWebhook} {
		t.Run(string(purpose), func(t *testing.T) {
			fake := rcfake.New()
			fake.SetCustomer(payingCustomer(firstUser))
			fake.MergeAliases(firstUser, []string{secondUser})
			snapshot, err := devClient(t, fake).GetSnapshot(context.Background(), firstUser, purpose)
			require.NoError(t, err)
			require.Contains(t, snapshot.Aliases, secondUser)
			cfg := domain.MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"PRODUCTION"}}
			decision := domain.DecidePull(snapshot, []domain.UserID{firstUser, secondUser}, cfg)
			require.Equal(t, domain.OutcomeConflictMultiUser, decision.Outcome)
			require.False(t, decision.Plan.GrantsPro)
			require.ElementsMatch(t, []domain.UserAction{{UserID: firstUser}, {UserID: secondUser}}, decision.Actions)
		})
	}
}

func TestFakeGraceScenarioGrantsUntilTheEntitlementDeadline(t *testing.T) {
	fake := rcfake.New()
	customer := payingCustomer(firstUser)
	ended := time.Now().Add(-time.Hour).Truncate(time.Millisecond)
	deadline := time.Now().Add(72 * time.Hour).Truncate(time.Millisecond)
	customer.Subscriptions[0].Status = "in_grace_period"
	customer.Subscriptions[0].EndsAt = &ended
	customer.Subscriptions[0].AccessExpiresAt = &deadline
	fake.SetCustomer(customer)
	snapshot, err := devClient(t, fake).GetSnapshot(context.Background(), firstUser, rcv2.PurposeSync)
	require.NoError(t, err)
	plan := domain.MapSnapshot(snapshot, domain.MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"PRODUCTION"}})
	require.True(t, plan.GrantsPro)
	require.Equal(t, domain.StateGracePeriod, plan.State)
	require.True(t, deadline.Equal(*plan.ExpiresAt))
}
