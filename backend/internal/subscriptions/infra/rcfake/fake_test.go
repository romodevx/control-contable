package rcfake

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestV2CustomerPurchaseAndScriptedFault(t *testing.T) {
	fake := New()
	server := httptest.NewServer(fake)
	defer server.Close()
	fake.QueueFault("/v2/projects/proj/customers/user", Fault{Status: http.StatusTooManyRequests, RetryAfter: "1"})
	requestPurchase(t, server.URL, PurchaseRequest{CustomerID: "user", ProductID: "monthly", EntitlementLookupKey: "pro", Store: "app_store", Environment: "sandbox", EndsAt: time.Now().Add(24 * time.Hour)})
	response, err := http.Get(server.URL + "/v2/projects/proj/customers/user")
	require.NoError(t, err)
	defer response.Body.Close()
	require.Equal(t, http.StatusTooManyRequests, response.StatusCode)
	response, err = http.Get(server.URL + "/v2/projects/proj/customers/user")
	require.NoError(t, err)
	defer response.Body.Close()
	var customer map[string]any
	require.NoError(t, json.NewDecoder(response.Body).Decode(&customer))
	require.Equal(t, http.StatusOK, response.StatusCode)
}

func TestAliasMergeAndTransferScenarios(t *testing.T) {
	fake := New()
	fake.SetCustomer(Customer{ID: "source", Subscriptions: []FakeSubscription{{ID: "sub", OriginalCustomerID: "source"}}})
	fake.MergeAliases("source", []string{"destination"})
	require.Equal(t, []string{"destination"}, fake.Customer("source").Aliases)
	server := httptest.NewServer(fake)
	defer server.Close()
	response, err := http.Get(server.URL + "/v2/projects/proj/customers/source/aliases")
	require.NoError(t, err)
	defer response.Body.Close()
	var aliases struct {
		Items []struct {
			ID string `json:"id"`
		} `json:"items"`
	}
	require.NoError(t, json.NewDecoder(response.Body).Decode(&aliases))
	require.Equal(t, []string{"source", "destination"}, []string{aliases.Items[0].ID, aliases.Items[1].ID})
	fake.SetCustomer(Customer{ID: "destination"})
	fake.Transfer("source", "destination")
	require.Empty(t, fake.Customer("source").Subscriptions)
	require.Equal(t, "source", fake.Customer("destination").Subscriptions[0].OriginalCustomerID)
}

func TestSignedWebhookEmitterAddsBearerAndHMAC(t *testing.T) {
	fake := New()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(r.Body)
		require.NoError(t, err)
		valid, err := VerifyWebhook(body, "signing-key", r.Header.Get("X-RevenueCat-Webhook-Signature"))
		require.NoError(t, err)
		require.True(t, valid)
		valid, err = VerifyWebhook(append(body, 'x'), "signing-key", r.Header.Get("X-RevenueCat-Webhook-Signature"))
		require.NoError(t, err)
		require.False(t, valid)
		require.Equal(t, "Bearer webhook-key", r.Header.Get("Authorization"))
		w.WriteHeader(http.StatusNoContent)
	}))
	defer server.Close()
	status, err := fake.EmitWebhook(context.Background(), server.URL, "webhook-key", "signing-key", []byte(`{"event":{"id":"evt"}}`), time.Unix(1797700000, 0))
	require.NoError(t, err)
	require.Equal(t, http.StatusNoContent, status)
}

func TestScriptedLatencyHonorsRequestCancellation(t *testing.T) {
	fake := New()
	server := httptest.NewServer(fake)
	defer server.Close()
	path := "/v2/projects/proj/customers/user"
	fake.QueueFault(path, Fault{Delay: 100 * time.Millisecond})
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Millisecond)
	defer cancel()
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, server.URL+path, nil)
	require.NoError(t, err)
	response, err := http.DefaultClient.Do(request)
	if response != nil {
		defer response.Body.Close()
	}
	require.Error(t, err)
}

func TestControlPurchaseAndGetSubscriptionSubset(t *testing.T) {
	fake := New()
	server := httptest.NewServer(fake)
	defer server.Close()
	requestPurchase(t, server.URL, PurchaseRequest{CustomerID: "u1", ProductID: "monthly", EntitlementLookupKey: "pro", Store: "play_store", Environment: "production", EndsAt: time.Date(2027, 1, 1, 0, 0, 0, 0, time.UTC)})
	response, err := http.Get(server.URL + "/v2/projects/proj/customers/u1/subscriptions?limit=100")
	require.NoError(t, err)
	defer response.Body.Close()
	require.Equal(t, http.StatusOK, response.StatusCode)
	var page struct {
		Items    []json.RawMessage `json:"items"`
		NextPage *string           `json:"next_page"`
	}
	require.NoError(t, json.NewDecoder(response.Body).Decode(&page))
	require.Len(t, page.Items, 1)
	require.Nil(t, page.NextPage)
}

func requestPurchase(t *testing.T, baseURL string, purchase PurchaseRequest) {
	t.Helper()
	body, err := json.Marshal(purchase)
	require.NoError(t, err)
	request, err := http.NewRequest(http.MethodPost, baseURL+"/_fake/purchase", bytes.NewReader(body))
	require.NoError(t, err)
	request.Header.Set("Content-Type", "application/json")
	response, err := http.DefaultClient.Do(request)
	require.NoError(t, err)
	defer response.Body.Close()
	require.Equal(t, http.StatusCreated, response.StatusCode)
}
