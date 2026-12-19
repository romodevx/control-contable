package aiassisthttp

import (
	"context"
	"errors"
	"time"

	openapi_types "github.com/oapi-codegen/runtime/types"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
	"github.com/romodevx/control-contable/backend/internal/platform/requestid"
)

// Advisor evaluates rules-first or AI-assisted deductibility advice.
type Advisor interface {
	Advise(ctx context.Context, request usecase.AdviceRequest) (usecase.AdviceResult, error)
}

// AdviceHandler adapts the frozen deductibility advice operation.
type AdviceHandler struct {
	advisor   Advisor
	taxpayers TaxpayerChecker
	clock     clock.Clock
}

// NewAdviceHandler builds the advice HTTP adapter.
func NewAdviceHandler(advisor Advisor, taxpayers TaxpayerChecker, clk clock.Clock) *AdviceHandler {
	return &AdviceHandler{advisor: advisor, taxpayers: taxpayers, clock: clk}
}

// GetDeductibilityAdvice implements POST /v1/taxpayers/{taxpayerId}/deductibility-advice.
func (h *AdviceHandler) GetDeductibilityAdvice(ctx context.Context, request gen.GetDeductibilityAdviceRequestObject) (gen.GetDeductibilityAdviceResponseObject, error) {
	userID, err := principal.UserID(ctx)
	if err != nil {
		return gen.GetDeductibilityAdvice401JSONResponse{UnauthorizedJSONResponse: gen.UnauthorizedJSONResponse{
			Body:    errorResponse(ctx, gen.ErrorCodeUnauthorized, "Authentication required."),
			Headers: gen.UnauthorizedResponseHeaders{WWWAuthenticate: `Bearer realm="control-contable"`},
		}}, nil
	}
	if request.Body == nil {
		return nil, apperr.New(apperr.CodeValidationFailed, "One or more fields are invalid.").WithFields(apperr.FieldError{Field: "body", Code: "required", Message: "This field is required."})
	}
	if h.advisor == nil || h.taxpayers == nil || h.clock == nil {
		return nil, apperr.New(apperr.CodeInternalError, apperr.InternalMessage)
	}
	taxpayerID := request.TaxpayerId.String()
	if err := h.taxpayers.CheckTaxpayer(ctx, userID, taxpayerID); err != nil {
		return nil, err
	}
	paidOn, err := fiscal.ParseDate(request.Body.PaidOn.Format("2006-01-02"))
	if err != nil {
		return nil, apperr.New(apperr.CodeValidationFailed, "One or more fields are invalid.").WithFields(apperr.FieldError{Field: "paid_on", Code: "format", Message: "Use YYYY-MM-DD."})
	}
	result, err := h.advisor.Advise(ctx, usecase.AdviceRequest{
		UserID: userID, TaxpayerID: taxpayerID, IdempotencyKey: request.Params.IdempotencyKey,
		Regime: fiscal.RegimeCode(request.Body.RegimeCode), CategoryCode: request.Body.CategoryCode,
		Description: request.Body.Description, AmountCents: request.Body.AmountCents, PaymentMethod: string(request.Body.PaymentMethod),
		HasCFDI: request.Body.HasCfdi, PaidOn: paidOn, RequestID: requestid.From(ctx),
	})
	if err != nil {
		if response := adviceError(ctx, err, h.clock.Now()); response != nil {
			return response, nil
		}
		return nil, err
	}
	quota := result.Quota.Advice
	cache := "no-store"
	body := gen.DeductibilityAdvice{
		Verdict: gen.DeductibilityAdviceVerdict(result.Advice.Verdict), Reasons: result.Advice.Reasons,
		LegalBasis: result.Advice.LegalBasis,
		Conditions: result.Advice.Conditions, Legend: result.Advice.Legend,
		Source: gen.DeductibilityAdviceSource(result.Source), SuggestedCategoryCode: result.SuggestedCategoryCode,
		Quota: gen.AiQuotaState{Used: quota.Used, Limit: quota.Limit, ResetsAt: quota.ResetsAt, UpgradeRequired: quota.UpgradeRequired},
	}
	if result.Advice.Citations != nil {
		citations := make([]gen.LegalCitation, 0, len(result.Advice.Citations))
		for _, citation := range result.Advice.Citations {
			citations = append(citations, gen.LegalCitation{
				Id: citation.ID, Document: gen.LegalDocumentCode(citation.Document), Reference: citation.Reference,
				Excerpt: citation.Excerpt, OfficialUrl: citation.OfficialURL,
				PublishedOn: openapi_types.Date{Time: citation.PublishedOn}, Origin: gen.LegalCitationOrigin(citation.Origin),
			})
		}
		body.Citations = &citations
	}
	if result.Advice.CorpusVersion != nil {
		body.CorpusVersion = result.Advice.CorpusVersion
	}
	if result.Advice.ActivityLink != nil {
		link := gen.ActivityLink(*result.Advice.ActivityLink)
		body.ActivityLink = &link
	}
	return gen.GetDeductibilityAdvice200JSONResponse{Body: body, Headers: gen.GetDeductibilityAdvice200ResponseHeaders{CacheControl: &cache}}, nil
}

func adviceError(ctx context.Context, err error, now time.Time) gen.GetDeductibilityAdviceResponseObject {
	var code gen.ErrorCode
	var message string
	var status int
	retry := 0
	var limited *usecase.ErrRateLimited
	switch {
	case errors.Is(err, usecase.ErrConsentRequired):
		code, message, status = gen.ErrorCodeConsentRequired, "Accept the current AI notice before processing.", 403
	case errors.Is(err, usecase.ErrIdempotencyConflict):
		code, message, status = gen.ErrorCodeIdempotencyConflict, "This key was already used. Send a new key to ask again.", 409
	case errors.Is(err, usecase.ErrQuotaExhausted):
		code, message, status, retry = gen.ErrorCodeQuotaExhausted, "AI quota exhausted.", 429, quotaRetryAfter(err, now)
	case errors.As(err, &limited):
		code, message, status, retry = gen.ErrorCodeRateLimited, "Too many requests.", 429, max(int((limited.RetryAfter+time.Second-1)/time.Second), 1)
	case errors.Is(err, usecase.ErrGlobalCostCapReached), errors.Is(err, domain.ErrUnavailable):
		code, message, status = gen.ErrorCodeUpstreamUnavailable, "Service temporarily unavailable.", 503
	default:
		return nil
	}
	body, cache := errorResponse(ctx, code, message), "no-store"
	switch status {
	case 403:
		return gen.GetDeductibilityAdvice403JSONResponse{Body: body, Headers: gen.GetDeductibilityAdvice403ResponseHeaders{CacheControl: &cache}}
	case 409:
		return gen.GetDeductibilityAdvice409JSONResponse{Body: body, Headers: gen.GetDeductibilityAdvice409ResponseHeaders{CacheControl: &cache}}
	case 429:
		return gen.GetDeductibilityAdvice429JSONResponse{Body: body, Headers: gen.GetDeductibilityAdvice429ResponseHeaders{CacheControl: &cache, RetryAfter: retry}}
	default:
		return gen.GetDeductibilityAdvice503JSONResponse{Body: body, Headers: gen.GetDeductibilityAdvice503ResponseHeaders{CacheControl: &cache}}
	}
}
