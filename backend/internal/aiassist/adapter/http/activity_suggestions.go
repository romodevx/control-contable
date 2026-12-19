package aiassisthttp

import (
	"context"
	"errors"
	"time"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
	"github.com/romodevx/control-contable/backend/internal/platform/requestid"
)

// ActivitySuggestor processes one economic activity suggestion request.
type ActivitySuggestor interface {
	Suggest(context.Context, usecase.ActivitySuggestionRequest) (usecase.ActivitySuggestionResult, error)
}

// ActivitySuggestionHandler adapts the suggestion use case to the frozen HTTP contract.
type ActivitySuggestionHandler struct {
	suggestor ActivitySuggestor
	clock     clock.Clock
}

// NewActivitySuggestionHandler constructs the economic activity suggestion endpoint handler.
func NewActivitySuggestionHandler(suggestor ActivitySuggestor, clk clock.Clock) *ActivitySuggestionHandler {
	if clk == nil {
		clk = clock.NewSystem()
	}
	return &ActivitySuggestionHandler{suggestor: suggestor, clock: clk}
}

// SuggestEconomicActivities implements POST /v1/economic-activity-suggestions.
func (h *ActivitySuggestionHandler) SuggestEconomicActivities(ctx context.Context, request gen.SuggestEconomicActivitiesRequestObject) (gen.SuggestEconomicActivitiesResponseObject, error) {
	userID, err := principal.UserID(ctx)
	if err != nil {
		return gen.SuggestEconomicActivities401JSONResponse{UnauthorizedJSONResponse: gen.UnauthorizedJSONResponse{
			Body:    errorResponse(ctx, gen.ErrorCodeUnauthorized, "Authentication required."),
			Headers: gen.UnauthorizedResponseHeaders{WWWAuthenticate: `Bearer realm="control-contable"`},
		}}, nil
	}
	if h.suggestor == nil || request.Body == nil || request.Params.IdempotencyKey == "" {
		return nil, apperr.New(apperr.CodeInternalError, apperr.InternalMessage)
	}
	result, err := h.suggestor.Suggest(ctx, usecase.ActivitySuggestionRequest{
		UserID: userID, IdempotencyKey: request.Params.IdempotencyKey,
		Description: request.Body.Description, RequestID: requestid.From(ctx),
	})
	if err != nil {
		if response := activitySuggestionError(ctx, err, h.clock.Now()); response != nil {
			return response, nil
		}
		return nil, err
	}
	suggestions := make([]gen.EconomicActivitySuggestion, 0, len(result.Suggestions))
	for _, item := range result.Suggestions {
		suggestions = append(suggestions, gen.EconomicActivitySuggestion{
			Code: item.Code, SatDescription: item.SATDescription, Label: item.Label, Confidence: float32(item.Confidence),
		})
	}
	cache := "no-store"
	return gen.SuggestEconomicActivities200JSONResponse{Body: gen.EconomicActivitySuggestions{Suggestions: suggestions}, Headers: gen.SuggestEconomicActivities200ResponseHeaders{CacheControl: &cache}}, nil
}

func activitySuggestionError(ctx context.Context, err error, now time.Time) gen.SuggestEconomicActivitiesResponseObject {
	var code gen.ErrorCode
	var message string
	var status, retry int
	var limited *usecase.ErrRateLimited
	switch {
	case errors.Is(err, usecase.ErrConsentRequired):
		code, message, status = gen.ErrorCodeConsentRequired, "Accept the current AI notice before processing.", 403
	case errors.Is(err, usecase.ErrIdempotencyConflict):
		code, message, status = gen.ErrorCodeIdempotencyConflict, "This key was already used. Send a new key to try again.", 409
	case errors.Is(err, usecase.ErrQuotaExhausted):
		code, message, status, retry = gen.ErrorCodeQuotaExhausted, "AI quota exhausted.", 429, quotaRetryAfter(err, now)
	case errors.As(err, &limited):
		code, message, status, retry = gen.ErrorCodeRateLimited, "Too many requests.", 429, max(int((limited.RetryAfter+time.Second-1)/time.Second), 1)
	case errors.Is(err, usecase.ErrNoActivityMatch):
		return activitySuggestionNoMatch(ctx)
	case errors.Is(err, usecase.ErrInvalidActivitySuggestionInput):
		return activitySuggestionInvalidDescription(ctx)
	case errors.Is(err, usecase.ErrGlobalCostCapReached), errors.Is(err, domain.ErrUnavailable), errors.Is(err, usecase.ErrInvalidActivitySuggestion):
		code, message, status = gen.ErrorCodeUpstreamUnavailable, "Service temporarily unavailable.", 503
	default:
		return nil
	}
	body, cache := errorResponse(ctx, code, message), "no-store"
	switch status {
	case 403:
		return gen.SuggestEconomicActivities403JSONResponse{Body: body, Headers: gen.SuggestEconomicActivities403ResponseHeaders{CacheControl: &cache}}
	case 409:
		return gen.SuggestEconomicActivities409JSONResponse{Body: body, Headers: gen.SuggestEconomicActivities409ResponseHeaders{CacheControl: &cache}}
	case 429:
		return gen.SuggestEconomicActivities429JSONResponse{Body: body, Headers: gen.SuggestEconomicActivities429ResponseHeaders{CacheControl: &cache, RetryAfter: retry}}
	case 503:
		return gen.SuggestEconomicActivities503JSONResponse{Body: body, Headers: gen.SuggestEconomicActivities503ResponseHeaders{CacheControl: &cache}}
	default:
		return gen.SuggestEconomicActivities500JSONResponse{Body: body}
	}
}

func activitySuggestionNoMatch(ctx context.Context) gen.SuggestEconomicActivitiesResponseObject {
	cache := "no-store"
	body := errorResponse(ctx, gen.ErrorCodeValidationFailed, "Describe la actividad de otra manera para encontrar coincidencias.")
	details := []gen.FieldError{{Field: "description", Code: "no_match", Message: "Describe la actividad de otra manera para encontrar coincidencias."}}
	body.Error.Details = &details
	return gen.SuggestEconomicActivities400JSONResponse{BadRequestJSONResponse: gen.BadRequestJSONResponse{
		Body: body, Headers: gen.BadRequestResponseHeaders{CacheControl: &cache},
	}}
}

func activitySuggestionInvalidDescription(ctx context.Context) gen.SuggestEconomicActivitiesResponseObject {
	cache := "no-store"
	const message = "La descripción debe tener entre 3 y 300 caracteres y no incluir caracteres invisibles."
	body := errorResponse(ctx, gen.ErrorCodeValidationFailed, message)
	details := []gen.FieldError{{Field: "description", Code: "invalid_description", Message: message}}
	body.Error.Details = &details
	return gen.SuggestEconomicActivities400JSONResponse{BadRequestJSONResponse: gen.BadRequestJSONResponse{
		Body: body, Headers: gen.BadRequestResponseHeaders{CacheControl: &cache},
	}}
}
