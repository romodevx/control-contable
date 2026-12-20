// Package subscriptionshttp is the subscriptions module's HTTP adapter: the RevenueCat
// webhook (receiveRevenueCatWebhook, M7-3.3), whose authentication (bearer + HMAC) runs
// before it in the router (webhookauth), and the app's status and sync
// (getSubscription, syncSubscription, M7-4.1 / M7-4.2) behind the bearer token.
package subscriptionshttp

import (
	"context"
	"errors"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http/webhookauth"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

// noStore is the webhook 200's Cache-Control.
const noStore = "no-store"

var (
	errInvalidEvent = apperr.New(apperr.CodeValidationFailed, "The event cannot be stored.")
	errUnavailable  = apperr.New(apperr.CodeUpstreamUnavailable, "The event could not be stored. Retry later.")
	errInternal     = apperr.New(apperr.CodeInternalError, apperr.InternalMessage)
)

// Ingestor is the webhook use case (*usecase.Ingestor).
type Ingestor interface {
	IngestEvent(ctx context.Context, in usecase.EventInput, bodySHA256 [32]byte) (usecase.IngestResult, error)
}

// WebhookHandler implements receiveRevenueCatWebhook of gen.StrictServerInterface.
type WebhookHandler struct {
	ingestor Ingestor
}

// NewWebhookHandler returns the handler over the use case.
func NewWebhookHandler(ingestor Ingestor) *WebhookHandler {
	return &WebhookHandler{ingestor: ingestor}
}

// ReceiveRevenueCatWebhook implements gen.StrictServerInterface (POST
// /v1/webhooks/revenuecat; ADR-0019 D6): 200 once the event is durable (processed,
// skipped, superseded, failed upstream or duplicate), 400 when it cannot be stored,
// 503 when the inbox is down (the only answer RC must retry).
func (h *WebhookHandler) ReceiveRevenueCatWebhook(ctx context.Context, req gen.ReceiveRevenueCatWebhookRequestObject) (gen.ReceiveRevenueCatWebhookResponseObject, error) {
	digest, verified := webhookauth.BodySHA256(ctx)
	if !verified || req.Body == nil {
		// Unreachable behind the authenticator; refuse rather than store an
		// unverified event.
		return nil, errInternal
	}
	_, err := h.ingestor.IngestEvent(ctx, eventInput(req.Body.Event), digest)
	switch {
	case err == nil:
		cacheControl := noStore
		return gen.ReceiveRevenueCatWebhook200Response{Headers: gen.ReceiveRevenueCatWebhook200ResponseHeaders{CacheControl: &cacheControl}}, nil
	case errors.Is(err, usecase.ErrInvalidEvent):
		return nil, errInvalidEvent
	case errors.Is(err, usecase.ErrInboxUnavailable):
		return nil, errUnavailable
	default:
		return nil, errInternal
	}
}

// eventInput copies the D4 allowlist from the decoded event; AdditionalProperties
// (subscriber attributes, prices, anything new) is never read.
func eventInput(e gen.RevenueCatWebhook_Event) usecase.EventInput {
	in := usecase.EventInput{
		ID: e.Id, Type: e.Type, EventTimestampMs: e.EventTimestampMs,
		Aliases: deref(e.Aliases), TransferredFrom: deref(e.TransferredFrom), TransferredTo: deref(e.TransferredTo),
		EntitlementIDs: deref(e.EntitlementIds), ExpirationAtMs: e.ExpirationAtMs, PurchasedAtMs: e.PurchasedAtMs,
		GracePeriodExpirationAtMs: e.GracePeriodExpirationAtMs, ProductID: e.ProductId, Store: e.Store,
		PeriodType: e.PeriodType, CancelReason: e.CancelReason, ExpirationReason: e.ExpirationReason,
	}
	if e.AppUserId != nil {
		in.AppUserID = *e.AppUserId
	}
	if e.OriginalAppUserId != nil {
		in.OriginalAppUserID = *e.OriginalAppUserId
	}
	if e.Environment != nil {
		in.Environment = string(*e.Environment)
	}
	return in
}

func deref(values *[]string) []string {
	if values == nil {
		return nil
	}
	return *values
}
