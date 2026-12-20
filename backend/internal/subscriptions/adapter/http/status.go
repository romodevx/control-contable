package subscriptionshttp

import (
	"context"
	"errors"

	"github.com/romodevx/control-contable/backend/adapter/http/accesshttp"
	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit"
	"github.com/romodevx/control-contable/backend/internal/platform/requestid"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

const (
	// bearerChallenge is the contract's fixed WWW-Authenticate value.
	bearerChallenge = `Bearer realm="control-contable"` //nolint:gosec // G101: an auth challenge, not a credential
	// msgAuthenticationRequired is the contract's Unauthorized message.
	msgAuthenticationRequired = "Authentication required."
	// msgSyncBudgetSpent is the 429 message, the same as the router limiter's.
	msgSyncBudgetSpent = "Too many requests. Try again later."
)

var errSyncUnavailable = apperr.New(apperr.CodeUpstreamUnavailable, "The store could not be checked. Try again later.")

// StatusGetter is getSubscription's use case (*usecase.StatusReader).
type StatusGetter interface {
	Get(ctx context.Context, user domain.UserID) (usecase.Status, error)
}

// StatusSyncer is syncSubscription's use case (*usecase.SubscriptionSync).
type StatusSyncer interface {
	Sync(ctx context.Context, user domain.UserID, key string) (usecase.Status, error)
}

// StatusHandler implements getSubscription and syncSubscription of
// gen.StrictServerInterface (M7-4.1, M7-4.2). The user is the principal the bearer
// authenticator verified; nothing in the request names another user.
type StatusHandler struct {
	status StatusGetter
	sync   StatusSyncer
}

// NewStatusHandler returns the handler over the use cases.
func NewStatusHandler(status StatusGetter, sync StatusSyncer) *StatusHandler {
	return &StatusHandler{status: status, sync: sync}
}

// GetSubscription implements gen.StrictServerInterface (GET /v1/subscription).
func (h *StatusHandler) GetSubscription(ctx context.Context, _ gen.GetSubscriptionRequestObject) (gen.GetSubscriptionResponseObject, error) {
	user, err := principal.UserID(ctx)
	if err != nil {
		return gen.GetSubscription401JSONResponse{UnauthorizedJSONResponse: unauthorized(ctx)}, nil
	}
	status, err := h.status.Get(ctx, domain.UserID(user))
	if err != nil {
		return nil, err
	}
	cacheControl := noStore
	return gen.GetSubscription200JSONResponse{
		Body: present(status), Headers: gen.GetSubscription200ResponseHeaders{CacheControl: &cacheControl},
	}, nil
}

// SyncSubscription implements gen.StrictServerInterface (POST /v1/subscription/sync).
// The router has refused any body and validated the Idempotency-Key (1-128).
func (h *StatusHandler) SyncSubscription(ctx context.Context, req gen.SyncSubscriptionRequestObject) (gen.SyncSubscriptionResponseObject, error) {
	user, err := principal.UserID(ctx)
	if err != nil {
		return gen.SyncSubscription401JSONResponse{UnauthorizedJSONResponse: unauthorized(ctx)}, nil
	}
	status, err := h.sync.Sync(ctx, domain.UserID(user), req.Params.IdempotencyKey)
	var spent *domain.BudgetSpentError
	switch {
	case err == nil:
		cacheControl := noStore
		return gen.SyncSubscription200JSONResponse{
			Body: present(status), Headers: gen.SyncSubscription200ResponseHeaders{CacheControl: &cacheControl},
		}, nil
	case errors.As(err, &spent):
		return syncBudgetSpent(ctx, ratelimit.RetryAfterSeconds(spent.RetryAfter)), nil
	case errors.Is(err, domain.ErrReadBudgetSpent):
		return syncBudgetSpent(ctx, 1), nil
	case errors.Is(err, usecase.ErrSyncUnavailable):
		return nil, errSyncUnavailable
	default:
		return nil, err
	}
}

// syncBudgetSpent is the 429 of a spent global sync share (ADR-0019 D8).
func syncBudgetSpent(ctx context.Context, retryAfter int) gen.SyncSubscription429JSONResponse {
	var body gen.ErrorResponse
	body.Error.Code = gen.ErrorCodeRateLimited
	body.Error.Message = msgSyncBudgetSpent
	body.Error.RequestId = requestid.From(ctx)
	cacheControl := noStore
	return gen.SyncSubscription429JSONResponse{TooManyRequestsJSONResponse: gen.TooManyRequestsJSONResponse{
		Body: body, Headers: gen.TooManyRequestsResponseHeaders{CacheControl: &cacheControl, RetryAfter: max(retryAfter, 1)},
	}}
}

// present maps the status to the contract (the access through accesshttp.Summary,
// the one AccessSummary presenter).
func present(s usecase.Status) gen.SubscriptionStatus {
	out := gen.SubscriptionStatus{Access: accesshttp.Summary(s.Access)}
	if s.SyncedAt != nil {
		at := s.SyncedAt.UTC()
		out.SyncedAt = &at
	}
	if s.Plan != nil {
		out.Plan = &gen.SubscriptionPlan{
			ProductId: s.Plan.ProductID, Store: gen.SubscriptionStore(s.Plan.Store), State: gen.SubscriptionState(s.Plan.State),
			ExpiresAt: s.Plan.ExpiresAt.UTC(), WillRenew: s.Plan.WillRenew, ManagementUrl: s.Plan.ManagementURL, Sandbox: s.Plan.Sandbox,
		}
		if s.Plan.Period != nil {
			period := gen.SubscriptionPeriod(*s.Plan.Period)
			out.Plan.Period = &period
		}
	}
	return out
}

// unauthorized is the contract's Unauthorized response with the bearer challenge.
func unauthorized(ctx context.Context) gen.UnauthorizedJSONResponse {
	var body gen.ErrorResponse
	body.Error.Code = gen.ErrorCodeUnauthorized
	body.Error.Message = msgAuthenticationRequired
	body.Error.RequestId = requestid.From(ctx)
	return gen.UnauthorizedJSONResponse{Body: body, Headers: gen.UnauthorizedResponseHeaders{WWWAuthenticate: bearerChallenge}}
}
