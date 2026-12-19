package rcv2

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

// Recorded RevenueCat REST v2 shapes (https://www.revenuecat.com/docs/api-v2), with
// RC's opaque ids (entl…, sub…) and the lookup_key we configure ("pro"). The
// subscription is in an access-granting grace period: ends_at is already past
// (RC keeps the store's last known expiration) and the customer's active
// entitlement carries the grace deadline.
const (
	graceCustomerID = "11111111-1111-4111-8111-111111111111"
	// readAt is 2026-12-19T12:00:00Z (the test clock).
	recordedCustomer = `{"object":"customer","id":"11111111-1111-4111-8111-111111111111","project_id":"proj1","first_seen_at":1658399423658,"last_seen_at":1658399423658,
"active_entitlements":{"object":"list","items":[{"object":"customer.active_entitlement","entitlement_id":"entla1b2c3d4e5","expires_at":1797940800000}],"next_page":null,"url":"/v2/projects/proj1/customers/11111111-1111-4111-8111-111111111111/active_entitlements"}}`
	recordedAliases            = `{"object":"list","items":[{"object":"customer.alias","id":"11111111-1111-4111-8111-111111111111","created_at":1658399423658},{"object":"customer.alias","id":"$RCAnonymousID:8f3e","created_at":1658399423658}],"next_page":null,"url":"/v2/projects/proj1/customers/11111111-1111-4111-8111-111111111111/aliases"}`
	recordedGraceSubscriptions = `{"object":"list","items":[{"object":"subscription","id":"sub1ab2c3d4e5","customer_id":"11111111-1111-4111-8111-111111111111","original_customer_id":"11111111-1111-4111-8111-111111111111","product_id":"prod1a2b3c4d5e",
"starts_at":1758000000000,"current_period_starts_at":1795089600000,"current_period_ends_at":1797674400000,"ends_at":1797674400000,"gives_access":true,"pending_payment":false,
"auto_renewal_status":"will_renew","status":"in_grace_period","total_revenue_in_usd":{"currency":"USD","gross":9.99,"commission":1.5,"tax":0,"proceeds":8.49},
"presented_offering_id":null,"entitlements":{"object":"list","items":[{"object":"entitlement","project_id":"proj1","id":"entla1b2c3d4e5","lookup_key":"pro","display_name":"Pro","created_at":1658399423658,"state":"active"}],"next_page":null,"url":"/v2/projects/proj1/subscriptions/sub1ab2c3d4e5/entitlements"},
"environment":"production","store":"play_store","store_subscription_identifier":"GPA.1234","ownership":"purchased","management_url":"https://play.google.com/store/account/subscriptions"}],"next_page":null,"url":"/v2/projects/proj1/customers/11111111-1111-4111-8111-111111111111/subscriptions"}`
)

func recordedServer(t *testing.T, customer, aliases, subscriptions string) *httptest.Server {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasSuffix(r.URL.Path, "/customers/"+graceCustomerID):
			_, _ = io.WriteString(w, customer)
		case strings.HasSuffix(r.URL.Path, "/aliases"):
			_, _ = io.WriteString(w, aliases)
		case strings.HasSuffix(r.URL.Path, "/subscriptions"):
			_, _ = io.WriteString(w, subscriptions)
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(server.Close)
	return server
}

func TestRecordedGraceShapeGrantsProUntilTheGraceDeadline(t *testing.T) {
	server := recordedServer(t, recordedCustomer, recordedAliases, recordedGraceSubscriptions)
	snapshot, err := testClient(t, server, nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
	require.NoError(t, err)
	require.Len(t, snapshot.Subscriptions, 1)
	sub := snapshot.Subscriptions[0]
	require.Equal(t, []string{"pro"}, sub.EntitlementKeys, "match on lookup_key, never on the opaque entl… id")
	require.Equal(t, domain.StateGracePeriod, sub.State)
	require.NotNil(t, sub.GracePeriodExpiresAt)
	graceDeadline := time.UnixMilli(1797940800000).UTC()
	require.Equal(t, graceDeadline, *sub.GracePeriodExpiresAt)
	require.True(t, sub.ExpiresAt.Before(snapshot.ReadAt), "the recorded ends_at is already past")

	user := domain.UserID(graceCustomerID)
	decision := domain.DecidePull(snapshot, []domain.UserID{user}, domain.MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"PRODUCTION", "SANDBOX"}})
	require.Equal(t, domain.OutcomeProcessed, decision.Outcome)
	require.True(t, decision.Plan.GrantsPro)
	require.Equal(t, domain.StateGracePeriod, decision.Plan.State)
	require.Equal(t, graceDeadline, *decision.Plan.ExpiresAt)
	require.Equal(t, []domain.UserAction{{UserID: user, Grant: true}}, decision.Actions)
}

func TestRecordedGraceWithoutActiveEntitlementFailsClosed(t *testing.T) {
	// Google Play lapse: active_entitlements is empty until the store extends the period.
	customer := `{"object":"customer","id":"` + graceCustomerID + `","active_entitlements":{"object":"list","items":[],"next_page":null}}`
	server := recordedServer(t, customer, recordedAliases, recordedGraceSubscriptions)
	snapshot, err := testClient(t, server, nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
	require.NoError(t, err)
	require.Nil(t, snapshot.Subscriptions[0].GracePeriodExpiresAt)
	plan := domain.MapSnapshot(snapshot, domain.MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"PRODUCTION"}})
	require.False(t, plan.GrantsPro)
	require.Equal(t, domain.StateExpired, plan.State)
}

func TestUnknownAndIncompleteStatusesNeverGrant(t *testing.T) {
	for _, status := range []string{"unknown", "incomplete", "a_future_status"} {
		t.Run(status, func(t *testing.T) {
			subs := strings.Replace(recordedGraceSubscriptions, `"status":"in_grace_period"`, `"status":"`+status+`"`, 1)
			subs = strings.Replace(subs, `"ends_at":1797674400000`, `"ends_at":1893456000000`, 1)
			snapshot, err := testClient(t, recordedServer(t, recordedCustomer, recordedAliases, subs), nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
			require.NoError(t, err)
			require.True(t, strings.Contains(subs, `"gives_access":true`))
			plan := domain.MapSnapshot(snapshot, domain.MappingConfig{EntitlementKey: "pro", AcceptedEnvironments: []string{"PRODUCTION"}})
			require.False(t, plan.GrantsPro)
		})
	}
}

func TestClientFollowsEntitlementAndActiveEntitlementPages(t *testing.T) {
	var entitlementPages, activePages atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasSuffix(r.URL.Path, "/customers/"+graceCustomerID):
			_, _ = io.WriteString(w, `{"id":"`+graceCustomerID+`","active_entitlements":{"items":[{"entitlement_id":"entlother000","expires_at":1893456000000}],"next_page":"/v2/projects/proj1/customers/`+graceCustomerID+`/active_entitlements?starting_after=entlother000"}}`)
		case strings.HasSuffix(r.URL.Path, "/active_entitlements"):
			activePages.Add(1)
			_, _ = io.WriteString(w, `{"items":[{"entitlement_id":"entla1b2c3d4e5","expires_at":1797940800000}],"next_page":null}`)
		case strings.HasSuffix(r.URL.Path, "/aliases"):
			_, _ = io.WriteString(w, `{"items":[],"next_page":null}`)
		case strings.HasSuffix(r.URL.Path, "/subscriptions/sub1ab2c3d4e5/entitlements"):
			entitlementPages.Add(1)
			_, _ = io.WriteString(w, `{"items":[{"id":"entla1b2c3d4e5","lookup_key":"pro","state":"active"}],"next_page":null}`)
		case strings.HasSuffix(r.URL.Path, "/subscriptions"):
			_, _ = io.WriteString(w, `{"items":[{"id":"sub1ab2c3d4e5","product_id":"p","gives_access":true,"status":"in_grace_period","ends_at":1797674400000,"environment":"production","store":"app_store",
"entitlements":{"items":[{"id":"entlother000","lookup_key":"other","state":"active"}],"next_page":"/v2/projects/proj1/subscriptions/sub1ab2c3d4e5/entitlements?starting_after=entlother000"}}],"next_page":null}`)
		default:
			http.NotFound(w, r)
		}
	}))
	defer server.Close()
	snapshot, err := testClient(t, server, nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
	require.NoError(t, err)
	require.Equal(t, 1, int(entitlementPages.Load()))
	require.Equal(t, 1, int(activePages.Load()))
	require.Equal(t, []string{"other", "pro"}, snapshot.Subscriptions[0].EntitlementKeys)
	require.Equal(t, time.UnixMilli(1893456000000).UTC(), *snapshot.Subscriptions[0].GracePeriodExpiresAt)
}

func TestClientRejectsUnsafeNextPages(t *testing.T) {
	for name, next := range map[string]string{
		"entitlements external host": `https://attacker.invalid/v2/projects/proj1/subscriptions/s/entitlements`,
		"entitlements plain http":    `http://api.revenuecat.com/v2/projects/proj1/subscriptions/s/entitlements`,
		"entitlements userinfo":      `https://probe@api.revenuecat.com/v2/projects/proj1/subscriptions/s/entitlements`,
		"entitlements other path":    `/v1/subscribers/x`,
	} {
		t.Run(name, func(t *testing.T) {
			server := recordedServer(t, recordedCustomer, recordedAliases, strings.Replace(recordedGraceSubscriptions, `"next_page":null,"url":"/v2/projects/proj1/subscriptions/sub1ab2c3d4e5/entitlements"`, `"next_page":"`+next+`"`, 1))
			_, err := testClient(t, server, nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
			require.ErrorContains(t, err, "outside the fixed API origin")
		})
	}
	t.Run("aliases external host", func(t *testing.T) {
		server := recordedServer(t, recordedCustomer, `{"items":[],"next_page":"https://attacker.invalid/v2/projects/proj1/customers/x/aliases"}`, recordedGraceSubscriptions)
		_, err := testClient(t, server, nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
		require.ErrorContains(t, err, "outside the fixed API origin")
	})
}

func TestClientReadsAllAliasPages(t *testing.T) {
	second := "22222222-2222-4222-8222-222222222222"
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasSuffix(r.URL.Path, "/customers/"+graceCustomerID):
			_, _ = io.WriteString(w, recordedCustomer)
		case strings.HasSuffix(r.URL.Path, "/aliases") && r.URL.Query().Get("starting_after") == "":
			require.Equal(t, "100", r.URL.Query().Get("limit"))
			_, _ = io.WriteString(w, `{"items":[{"id":"`+graceCustomerID+`"}],"next_page":"/v2/projects/proj1/customers/`+graceCustomerID+`/aliases?starting_after=a1"}`)
		case strings.HasSuffix(r.URL.Path, "/aliases"):
			_, _ = io.WriteString(w, `{"items":[{"id":"`+second+`"}],"next_page":null}`)
		case strings.HasSuffix(r.URL.Path, "/subscriptions"):
			_, _ = io.WriteString(w, recordedGraceSubscriptions)
		}
	}))
	defer server.Close()
	snapshot, err := testClient(t, server, nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
	require.NoError(t, err)
	require.Equal(t, []string{graceCustomerID, second}, snapshot.Aliases)
}

func TestClientAliasOrLaterPage404IsAnErrorNotNone(t *testing.T) {
	t.Run("aliases 404", func(t *testing.T) {
		server := recordedServer(t, recordedCustomer, "", recordedGraceSubscriptions)
		server.Config.Handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if strings.HasSuffix(r.URL.Path, "/customers/"+graceCustomerID) {
				_, _ = io.WriteString(w, recordedCustomer)
				return
			}
			http.NotFound(w, r)
		})
		_, err := testClient(t, server, nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
		require.Error(t, err)
	})
	t.Run("later subscriptions page 404", func(t *testing.T) {
		paged := strings.Replace(recordedGraceSubscriptions, `"next_page":null,"url":"/v2/projects/proj1/customers/`, `"next_page":"/v2/projects/proj1/customers/`+graceCustomerID+`/subscriptions?starting_after=sub1","url":"/v2/projects/proj1/customers/`, 1)
		server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			switch {
			case strings.HasSuffix(r.URL.Path, "/customers/"+graceCustomerID):
				_, _ = io.WriteString(w, recordedCustomer)
			case strings.HasSuffix(r.URL.Path, "/aliases"):
				_, _ = io.WriteString(w, recordedAliases)
			case strings.HasSuffix(r.URL.Path, "/subscriptions") && r.URL.Query().Get("starting_after") == "":
				_, _ = io.WriteString(w, paged)
			default:
				http.NotFound(w, r)
			}
		}))
		defer server.Close()
		_, err := testClient(t, server, nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
		require.Error(t, err, "a later-page 404 must be retried, not read as \"no subscription\"")
	})
}

func TestClientRefusesRedirects(t *testing.T) {
	var calls atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		http.Redirect(w, r, "/v2/projects/proj1/customers/other", http.StatusFound)
	}))
	defer server.Close()
	_, err := testClient(t, server, nil).GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
	require.ErrorContains(t, err, "HTTP 302")
	require.Equal(t, 1, int(calls.Load()), "the redirect target must never be requested")
}

func TestRetryWaitHonoursContextCancellation(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Retry-After", "2")
		w.WriteHeader(http.StatusServiceUnavailable)
	}))
	defer server.Close()
	c := testClient(t, server, sleepContext)
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	started := time.Now()
	_, err := c.GetSnapshot(ctx, graceCustomerID, PurposeSync)
	require.ErrorIs(t, err, context.DeadlineExceeded)
	require.Less(t, time.Since(started), time.Second, "the retry wait must stop when the caller gives up")
}

func TestTransportErrorDoesNotLeakCustomerID(t *testing.T) {
	c := newTestClient("key-hidden", "proj", roundTripFunc(func(*http.Request) (*http.Response, error) {
		return nil, errors.New("connection reset")
	}), nil)
	_, err := c.GetSnapshot(context.Background(), graceCustomerID, PurposeSync)
	require.Error(t, err)
	require.NotContains(t, err.Error(), graceCustomerID)
	require.NotContains(t, err.Error(), "key-hidden")
}

func TestRequestURLRejectsAbsoluteURLsOnAnotherScheme(t *testing.T) {
	c := newTestClient("k", "proj", nil, nil)
	_, err := c.requestURL("http://api.revenuecat.com/v2/projects/proj/customers/x")
	require.Error(t, err)
	_, err = c.requestURL("https://api.revenuecat.com/v2/projects/proj/customers/x")
	require.NoError(t, err)
}

func TestConstructorsRequireTheSharedBudget(t *testing.T) {
	_, err := NewClient("key", "proj", nil)
	require.ErrorIs(t, err, errMissingBudget)
	_, err = NewSharedBudgetClient("key", "proj", nil)
	require.ErrorIs(t, err, errMissingBudget)
	c, err := NewClient("key", "proj", &budgetStub{allowed: true})
	require.NoError(t, err)
	require.Equal(t, baseURL, c.origin.String()+"/v2")
	require.NotNil(t, c.http.CheckRedirect)
}

func TestDevClientBaseURLIsRefusedOutsideDev(t *testing.T) {
	for _, env := range []string{"", "staging", "production", "DEV", "dev "} {
		t.Run(fmt.Sprintf("%q", env), func(t *testing.T) {
			_, err := NewDevClient(env, "http://127.0.0.1:8081", "key", "proj", &budgetStub{allowed: true})
			require.ErrorIs(t, err, errDevOnlyBaseURL)
		})
	}
	for _, raw := range []string{"", "127.0.0.1:8081", "ftp://rcfake:8081", "http://probe@rcfake:8081", "http://rcfake:8081/other", "http://rcfake:8081?x=1"} {
		t.Run("invalid "+raw, func(t *testing.T) {
			_, err := NewDevClient("dev", raw, "key", "proj", &budgetStub{allowed: true})
			require.Error(t, err)
		})
	}
	_, err := NewDevClient("dev", "http://rcfake:8081", "key", "proj", nil)
	require.ErrorIs(t, err, errMissingBudget)
}
