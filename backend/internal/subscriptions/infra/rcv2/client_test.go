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

func TestClientGetsCustomerAndBoundedSubscriptionPages(t *testing.T) {
	var calls atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		require.Equal(t, "Bearer top-secret", r.Header.Get("Authorization"))
		require.Contains(t, r.URL.Path, "/projects/proj1/customers/user-1")
		switch {
		case strings.HasSuffix(r.URL.Path, "/customers/user-1"):
			_, _ = io.WriteString(w, `{"id":"user-1","active_entitlements":{"items":[{"entitlement_id":"entla1b2c3d4e5","expires_at":1893456000000}],"next_page":null}}`)
		case strings.HasSuffix(r.URL.Path, "/aliases"):
			_, _ = io.WriteString(w, `{"object":"list","items":[{"object":"customer.alias","id":"user-1","created_at":1658399423658}],"next_page":null}`)
		case strings.HasSuffix(r.URL.Path, "/subscriptions") && r.URL.Query().Get("starting_after") == "":
			calls.Add(1)
			_, _ = io.WriteString(w, `{"items":[{"id":"sub-a","product_id":"p1","gives_access":true,"status":"active","ends_at":1893456000000,"auto_renewal_status":"will_renew","environment":"production","store":"app_store","entitlements":{"items":[{"object":"entitlement","id":"entla1b2c3d4e5","lookup_key":"pro","state":"active"}],"next_page":null}}],"next_page":"/v2/projects/proj1/customers/user-1/subscriptions?starting_after=next"}`)
		case strings.HasSuffix(r.URL.Path, "/subscriptions") && r.URL.Query().Get("starting_after") == "next":
			calls.Add(1)
			_, _ = io.WriteString(w, `{"items":[{"id":"sub-b","product_id":"p2","gives_access":false,"status":"in_billing_retry","ends_at":null,"auto_renewal_status":"will_not_renew","environment":"sandbox","store":"play_store","entitlements":{"items":[{"object":"entitlement","id":"entla1b2c3d4e5","lookup_key":"pro","state":"active"}],"next_page":null}}],"next_page":null}`)
		default:
			http.NotFound(w, r)
		}
	}))
	defer server.Close()
	c := testClient(t, server, nil)
	snapshot, err := c.GetSnapshot(context.Background(), "user-1", PurposeSync)
	require.NoError(t, err)
	require.Equal(t, 2, int(calls.Load()))
	require.Len(t, snapshot.Subscriptions, 2)
	require.Equal(t, "sub-a", snapshot.Subscriptions[0].ID)
	require.Equal(t, []string{"pro"}, snapshot.Subscriptions[0].EntitlementKeys)
	require.Equal(t, []string{"user-1"}, snapshot.Aliases)
	require.Equal(t, "production", snapshot.Subscriptions[0].Environment)
	require.Equal(t, "billing_retry", string(snapshot.Subscriptions[1].State))
	require.Nil(t, snapshot.Subscriptions[1].ExpiresAt)
}

func TestClient404MapsToNone(t *testing.T) {
	for _, missingPath := range []string{"customer", "subscriptions"} {
		t.Run(missingPath, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if missingPath == "subscriptions" && strings.HasSuffix(r.URL.Path, "/customers/user") {
					_, _ = io.WriteString(w, `{"id":"user"}`)
					return
				}
				if missingPath == "subscriptions" && strings.HasSuffix(r.URL.Path, "/aliases") {
					_, _ = io.WriteString(w, `{"items":[],"next_page":null}`)
					return
				}
				http.NotFound(w, r)
			}))
			defer server.Close()
			snapshot, err := testClient(t, server, nil).GetSnapshot(context.Background(), "user", PurposeSync)
			require.NoError(t, err)
			require.Empty(t, snapshot.Subscriptions)
		})
	}
}

func TestClientRetryStatusAndBreakerClassification(t *testing.T) {
	tests := []struct {
		name       string
		status     int
		wantCalls  int
		wantErr    bool
		wantBreaks int
	}{
		{name: "429 with Retry-After above the cap is not retried", status: http.StatusTooManyRequests, wantCalls: 1, wantErr: true},
		{name: "5xx retries and counts breaker failures", status: http.StatusServiceUnavailable, wantCalls: 2, wantErr: true, wantBreaks: 2},
		{name: "other 4xx alerts without retry or breaker", status: http.StatusForbidden, wantCalls: 1, wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			var calls atomic.Int32
			var alerts atomic.Int32
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				calls.Add(1)
				w.Header().Set("Retry-After", "4")
				w.WriteHeader(tt.status)
			}))
			defer server.Close()
			var waits []time.Duration
			c := testClient(t, server, func(_ context.Context, d time.Duration) error { waits = append(waits, d); return nil })
			c.alert = func(int) { alerts.Add(1) }
			_, err := c.GetSnapshot(context.Background(), "user", PurposeSync)
			if tt.wantErr {
				require.Error(t, err)
			}
			require.Equal(t, tt.wantCalls, int(calls.Load()))
			require.Equal(t, tt.wantBreaks, c.failures)
			require.Equal(t, tt.status == http.StatusForbidden, alerts.Load() > 0)
			if tt.status == http.StatusTooManyRequests {
				require.Empty(t, waits, "a Retry-After beyond the 2 s cap must not burn a second budget token")
			}
		})
	}
}

func TestClientBoundsPaginationAndRejectsExternalNextPage(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/customers/user") {
			_, _ = io.WriteString(w, `{"id":"user"}`)
			return
		}
		if strings.HasSuffix(r.URL.Path, "/aliases") {
			_, _ = io.WriteString(w, `{"items":[],"next_page":null}`)
			return
		}
		_, _ = io.WriteString(w, `{"items":[],"next_page":"https://attacker.invalid/steal"}`)
	}))
	defer server.Close()
	_, err := testClient(t, server, nil).GetSnapshot(context.Background(), "user", PurposeSync)
	require.Error(t, err)
	require.Contains(t, err.Error(), "pagination")
}

func TestClientBoundsPageCountAndMalformedResponses(t *testing.T) {
	t.Run("page limit", func(t *testing.T) {
		var subscriptions atomic.Int32
		server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if strings.HasSuffix(r.URL.Path, "/customers/user") {
				_, _ = io.WriteString(w, `{"id":"user"}`)
				return
			}
			if strings.HasSuffix(r.URL.Path, "/aliases") {
				_, _ = io.WriteString(w, `{"items":[],"next_page":null}`)
				return
			}
			subscriptions.Add(1)
			_, _ = io.WriteString(w, `{"items":[],"next_page":"/v2/projects/proj/customers/user/subscriptions?starting_after=next"}`)
		}))
		defer server.Close()
		client := testClient(t, server, nil)
		client.maxPages = 1
		_, err := client.GetSnapshot(context.Background(), "user", PurposeSync)
		require.ErrorContains(t, err, "page limit")
		require.Equal(t, 1, int(subscriptions.Load()))
	})
	t.Run("malformed customer json", func(t *testing.T) {
		server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = io.WriteString(w, `{`) }))
		defer server.Close()
		_, err := testClient(t, server, nil).GetSnapshot(context.Background(), "user", PurposeSync)
		require.ErrorContains(t, err, "response JSON")
	})
}

func TestClientTimeoutCancellationAndBudgetDenial(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = io.WriteString(w, `{"id":"user"}`) }))
	defer server.Close()
	c := testClient(t, server, nil)
	require.Equal(t, requestTimeout, c.http.Timeout)

	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	_, err := c.GetSnapshot(ctx, "user", PurposeSync)
	require.ErrorIs(t, err, context.Canceled)
	require.Zero(t, c.failures, "caller cancellation must not count as an outage")

	denied := &budgetStub{allowed: false, wait: 3 * time.Second}
	c = newClient("key", "proj", productionOrigin(), roundTripFunc(func(*http.Request) (*http.Response, error) {
		t.Fatal("network request must not be sent when the shared budget denies")
		return nil, nil
	}), denied, time.Now, func(time.Duration) time.Duration { return 0 }, noSleep, 10)
	_, err = c.GetSnapshot(context.Background(), "user", PurposeSync)
	require.ErrorContains(t, err, "shared budget")
	require.ErrorIs(t, err, domain.ErrReadBudgetSpent, "a spent share is not an outage: callers yield or answer 429")
	var spent *domain.BudgetSpentError
	require.True(t, errors.As(err, &spent))
	require.Equal(t, 3*time.Second, spent.RetryAfter)
	require.Zero(t, c.failures, "a spent share never counts toward the breaker")
	require.Equal(t, 1, denied.calls)
}

type budgetStub struct {
	calls   int
	allowed bool
	wait    time.Duration
}

func (b *budgetStub) Take(context.Context, Purpose) (bool, time.Duration, error) {
	b.calls++
	return b.allowed, b.wait, nil
}

func TestCircuitOpensAfterFiveConsecutiveCountedFailures(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(http.StatusInternalServerError) }))
	defer server.Close()
	c := testClient(t, server, nil)
	for i := 0; i < 3; i++ {
		_, _ = c.GetSnapshot(context.Background(), "user", PurposeSync)
	}
	_, err := c.GetSnapshot(context.Background(), "user", PurposeSync)
	require.Error(t, err)
	require.True(t, errors.Is(err, errCircuitOpen))
}

func TestTransportFailureRetriesAndDoesNotLeakKey(t *testing.T) {
	var calls atomic.Int32
	transport := roundTripFunc(func(r *http.Request) (*http.Response, error) {
		calls.Add(1)
		return nil, fmt.Errorf("socket closed")
	})
	c := newTestClient("key-hidden", "proj", transport, nil)
	_, err := c.GetSnapshot(context.Background(), "a-user", PurposeSync)
	require.Error(t, err)
	require.NotContains(t, err.Error(), "key-hidden")
	require.Equal(t, 2, int(calls.Load()))
}

func noSleep(context.Context, time.Duration) error { return nil }

func testClient(t *testing.T, server *httptest.Server, sleep func(context.Context, time.Duration) error) *Client {
	t.Helper()
	transport := roundTripFunc(func(r *http.Request) (*http.Response, error) {
		copyRequest := r.Clone(r.Context())
		copyRequest.URL.Scheme = "http"
		copyRequest.URL.Host = strings.TrimPrefix(server.URL, "http://")
		copyRequest.Host = copyRequest.URL.Host
		return http.DefaultTransport.RoundTrip(copyRequest)
	})
	return newTestClient("top-secret", "proj1", transport, sleep)
}

func newTestClient(key, project string, transport http.RoundTripper, sleep func(context.Context, time.Duration) error) *Client {
	if sleep == nil {
		sleep = noSleep
	}
	return newClient(key, project, productionOrigin(), transport, nil, func() time.Time { return time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC) }, func(time.Duration) time.Duration { return 0 }, sleep, 10)
}

type roundTripFunc func(*http.Request) (*http.Response, error)

func (f roundTripFunc) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }
