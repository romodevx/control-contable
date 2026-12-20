package subscriptionshttp_test

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
	subscriptionshttp "github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

const caller = "0199d4a2-7c1e-7b3a-9f10-2c5e8a1b4d01"

type fakeStatus struct {
	status usecase.Status
	err    error
	users  []domain.UserID
	keys   []string
}

func (f *fakeStatus) Get(_ context.Context, user domain.UserID) (usecase.Status, error) {
	f.users = append(f.users, user)
	return f.status, f.err
}

func (f *fakeStatus) Sync(_ context.Context, user domain.UserID, key string) (usecase.Status, error) {
	f.users = append(f.users, user)
	f.keys = append(f.keys, key)
	return f.status, f.err
}

func authed() context.Context {
	return principal.With(context.Background(), principal.Principal{UserID: caller})
}

func TestGetSubscription_PresentsTheStatus(t *testing.T) {
	synced := time.Date(2026, 12, 19, 16, 0, 0, 0, time.UTC)
	expires := synced.Add(30 * 24 * time.Hour)
	period, url := "monthly", "https://apps.apple.com/account/subscriptions"
	status := &fakeStatus{status: usecase.Status{
		Access: access.View{Level: access.LevelPro},
		Plan: &usecase.StatusPlan{
			ProductID: "cc_pro_monthly", Period: &period, Store: "app_store", State: domain.StateGracePeriod,
			ExpiresAt: expires, WillRenew: true, ManagementURL: &url,
		},
		SyncedAt: &synced,
	}}
	h := subscriptionshttp.NewStatusHandler(status, status)

	resp, err := h.GetSubscription(authed(), gen.GetSubscriptionRequestObject{})

	require.NoError(t, err)
	rec := httptest.NewRecorder()
	require.NoError(t, resp.VisitGetSubscriptionResponse(rec))
	assert.Equal(t, 200, rec.Code)
	assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
	assert.JSONEq(t, `{
		"access":{"access":"pro","trial_ends_at":null,"trial_days_left":null,"incomes_remaining":null,"expenses_remaining":null},
		"plan":{"product_id":"cc_pro_monthly","period":"monthly","store":"app_store","state":"grace_period",
		        "expires_at":"2027-01-18T16:00:00Z","will_renew":true,
		        "management_url":"https://apps.apple.com/account/subscriptions","sandbox":false},
		"synced_at":"2026-12-19T16:00:00Z"}`, rec.Body.String())
	assert.Equal(t, []domain.UserID{caller}, status.users, "the token's user only")
}

func TestGetSubscription_BeforeAnyRead(t *testing.T) {
	status := &fakeStatus{status: usecase.Status{Access: access.View{Level: access.LevelReadOnly, IncomesRemaining: ptr(0), ExpensesRemaining: ptr(0)}}}
	resp, err := subscriptionshttp.NewStatusHandler(status, status).GetSubscription(authed(), gen.GetSubscriptionRequestObject{})

	require.NoError(t, err)
	rec := httptest.NewRecorder()
	require.NoError(t, resp.VisitGetSubscriptionResponse(rec))
	var body map[string]any
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &body))
	assert.Nil(t, body["plan"])
	assert.Nil(t, body["synced_at"])
}

func TestStatusHandler_Unauthenticated(t *testing.T) {
	status := &fakeStatus{}
	h := subscriptionshttp.NewStatusHandler(status, status)

	get, err := h.GetSubscription(context.Background(), gen.GetSubscriptionRequestObject{})
	require.NoError(t, err)
	assert.IsType(t, gen.GetSubscription401JSONResponse{}, get)
	sync, err := h.SyncSubscription(context.Background(), gen.SyncSubscriptionRequestObject{Params: gen.SyncSubscriptionParams{IdempotencyKey: "k"}})
	require.NoError(t, err)
	assert.IsType(t, gen.SyncSubscription401JSONResponse{}, sync)
	assert.Empty(t, status.users)
}

func TestSyncSubscription_Answers(t *testing.T) {
	t.Run("200 with the status, for the caller and the key", func(t *testing.T) {
		status := &fakeStatus{status: usecase.Status{Access: access.View{Level: access.LevelPro}}}
		resp, err := subscriptionshttp.NewStatusHandler(status, status).SyncSubscription(authed(),
			gen.SyncSubscriptionRequestObject{Params: gen.SyncSubscriptionParams{IdempotencyKey: "key-1"}})

		require.NoError(t, err)
		rec := httptest.NewRecorder()
		require.NoError(t, resp.VisitSyncSubscriptionResponse(rec))
		assert.Equal(t, 200, rec.Code)
		assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
		assert.Equal(t, []string{"key-1"}, status.keys)
	})

	t.Run("429 with Retry-After when the sync share is spent", func(t *testing.T) {
		status := &fakeStatus{err: fmt.Errorf("wrapped: %w", &domain.BudgetSpentError{RetryAfter: 1500 * time.Millisecond})}
		resp, err := subscriptionshttp.NewStatusHandler(status, status).SyncSubscription(authed(),
			gen.SyncSubscriptionRequestObject{Params: gen.SyncSubscriptionParams{IdempotencyKey: "key-1"}})

		require.NoError(t, err)
		rec := httptest.NewRecorder()
		require.NoError(t, resp.VisitSyncSubscriptionResponse(rec))
		assert.Equal(t, 429, rec.Code)
		assert.Equal(t, "2", rec.Header().Get("Retry-After"), "rounded up to whole seconds")
		assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
		assert.Contains(t, rec.Body.String(), `"code":"rate_limited"`)
	})

	t.Run("503 upstream_unavailable when RevenueCat is down", func(t *testing.T) {
		status := &fakeStatus{err: fmt.Errorf("x: %w", usecase.ErrSyncUnavailable)}
		_, err := subscriptionshttp.NewStatusHandler(status, status).SyncSubscription(authed(),
			gen.SyncSubscriptionRequestObject{Params: gen.SyncSubscriptionParams{IdempotencyKey: "key-1"}})

		var appErr *apperr.Error
		require.ErrorAs(t, err, &appErr)
		assert.Equal(t, apperr.CodeUpstreamUnavailable, appErr.Code)
	})

	t.Run("anything else is a 500 the router logs", func(t *testing.T) {
		status := &fakeStatus{err: assert.AnError}
		_, err := subscriptionshttp.NewStatusHandler(status, status).SyncSubscription(authed(),
			gen.SyncSubscriptionRequestObject{Params: gen.SyncSubscriptionParams{IdempotencyKey: "key-1"}})
		require.ErrorIs(t, err, assert.AnError)
	})
}
