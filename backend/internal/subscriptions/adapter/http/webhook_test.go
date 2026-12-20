package subscriptionshttp_test

import (
	"context"
	"errors"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	subscriptionshttp "github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http/webhookauth"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

type fakeIngestor struct {
	got    usecase.EventInput
	digest [32]byte
	result usecase.IngestResult
	err    error
	calls  int
}

func (f *fakeIngestor) IngestEvent(_ context.Context, in usecase.EventInput, digest [32]byte) (usecase.IngestResult, error) {
	f.calls++
	f.got, f.digest = in, digest
	return f.result, f.err
}

func ptr[T any](v T) *T { return &v }

func request() gen.ReceiveRevenueCatWebhookRequestObject {
	env := gen.RevenueCatWebhookEventEnvironment("SANDBOX")
	return gen.ReceiveRevenueCatWebhookRequestObject{Body: &gen.RevenueCatWebhook{
		ApiVersion: "1.0",
		Event: gen.RevenueCatWebhook_Event{
			Id: "evt-1", Type: "RENEWAL", AppUserId: ptr("0199d4a2-7c1e-7b3a-9f10-2c5e8a1b4d01"),
			OriginalAppUserId: ptr("0199d4a2-7c1e-7b3a-9f10-2c5e8a1b4d01"), Aliases: &[]string{"a"},
			TransferredFrom: &[]string{"b"}, TransferredTo: &[]string{"c"},
			Environment: &env, EventTimestampMs: 1766145600000, ExpirationAtMs: ptr(int64(2)),
			PurchasedAtMs: ptr(int64(1)), GracePeriodExpirationAtMs: ptr(int64(3)),
			ProductId: ptr("cc_pro_monthly"), EntitlementIds: &[]string{"pro"}, Store: ptr("APP_STORE"),
			PeriodType: ptr("NORMAL"), CancelReason: ptr("UNSUBSCRIBE"), ExpirationReason: ptr("BILLING_ERROR"),
			AdditionalProperties: map[string]any{"subscriber_attributes": map[string]any{"$email": "x"}, "price": 99},
		},
	}}
}

func TestReceiveRevenueCatWebhook_MapsTheAllowlistAndAnswers200NoStore(t *testing.T) {
	ing := &fakeIngestor{result: usecase.IngestResult{Stored: true, Outcome: domain.OutcomeProcessed}}
	h := subscriptionshttp.NewWebhookHandler(ing)
	sum := [32]byte{9}

	resp, err := h.ReceiveRevenueCatWebhook(webhookauth.WithBodySHA256(t.Context(), sum), request())

	require.NoError(t, err)
	ok, isOK := resp.(gen.ReceiveRevenueCatWebhook200Response)
	require.True(t, isOK)
	assert.Equal(t, "no-store", *ok.Headers.CacheControl)
	assert.Equal(t, sum, ing.digest)
	assert.Equal(t, usecase.EventInput{
		ID: "evt-1", Type: "RENEWAL", Environment: "SANDBOX", AppUserID: "0199d4a2-7c1e-7b3a-9f10-2c5e8a1b4d01",
		OriginalAppUserID: "0199d4a2-7c1e-7b3a-9f10-2c5e8a1b4d01", Aliases: []string{"a"},
		TransferredFrom: []string{"b"}, TransferredTo: []string{"c"}, EventTimestampMs: 1766145600000,
		ExpirationAtMs: ptr(int64(2)), PurchasedAtMs: ptr(int64(1)), GracePeriodExpirationAtMs: ptr(int64(3)),
		ProductID: ptr("cc_pro_monthly"), EntitlementIDs: []string{"pro"}, Store: ptr("APP_STORE"),
		PeriodType: ptr("NORMAL"), CancelReason: ptr("UNSUBSCRIBE"), ExpirationReason: ptr("BILLING_ERROR"),
	}, ing.got, "unknown properties never reach the use case")
}

func TestReceiveRevenueCatWebhook_DuplicateIs200(t *testing.T) {
	h := subscriptionshttp.NewWebhookHandler(&fakeIngestor{result: usecase.IngestResult{Duplicate: true}})
	resp, err := h.ReceiveRevenueCatWebhook(webhookauth.WithBodySHA256(t.Context(), [32]byte{}), request())
	require.NoError(t, err)
	assert.IsType(t, gen.ReceiveRevenueCatWebhook200Response{}, resp)
}

func TestReceiveRevenueCatWebhook_Errors(t *testing.T) {
	tests := []struct {
		name string
		err  error
		code apperr.Code
	}{
		{"invalid event is 400", errors.Join(usecase.ErrInvalidEvent, errors.New("environment")), apperr.CodeValidationFailed},
		{"inbox down is 503", errors.Join(usecase.ErrInboxUnavailable, errors.New("dial")), apperr.CodeUpstreamUnavailable},
		{"anything else is 500", errors.New("boom"), apperr.CodeInternalError},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			h := subscriptionshttp.NewWebhookHandler(&fakeIngestor{err: tt.err})
			_, err := h.ReceiveRevenueCatWebhook(webhookauth.WithBodySHA256(t.Context(), [32]byte{}), request())
			var appErr *apperr.Error
			require.ErrorAs(t, err, &appErr)
			assert.Equal(t, tt.code, appErr.Code)
			assert.NotContains(t, appErr.Message, "dial", "no internal detail in the answer")
		})
	}
}

// The digest comes from the authenticator; without it the request never passed it.
func TestReceiveRevenueCatWebhook_RefusesWithoutAVerifiedBody(t *testing.T) {
	ing := &fakeIngestor{}
	h := subscriptionshttp.NewWebhookHandler(ing)
	_, err := h.ReceiveRevenueCatWebhook(t.Context(), request())
	require.Error(t, err)
	assert.Zero(t, ing.calls)
}
