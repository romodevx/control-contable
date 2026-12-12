// Package aiassisthttp adapts the AI quota use case to the generated HTTP contract.
package aiassisthttp

import (
	"context"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
	"github.com/romodevx/control-contable/backend/internal/platform/requestid"
)

// QuotaStateReader returns the caller's quota summary.
type QuotaStateReader interface {
	State(ctx context.Context, userID string) (usecase.Quota, error)
}

// ConsentAcceptor records the authenticated caller's acceptance of a notice.
type ConsentAcceptor interface {
	Accept(ctx context.Context, userID, version string) error
}

// Handler implements the AI quota and consent HTTP operations.
type Handler struct {
	quota   QuotaStateReader
	consent ConsentAcceptor
}

// NewHandler constructs the quota HTTP adapter.
func NewHandler(quota QuotaStateReader, consent ConsentAcceptor) *Handler {
	return &Handler{quota: quota, consent: consent}
}

// GetAiQuota implements GET /v1/me/ai-quota.
func (h *Handler) GetAiQuota(ctx context.Context, _ gen.GetAiQuotaRequestObject) (gen.GetAiQuotaResponseObject, error) {
	userID, err := principal.UserID(ctx)
	if err != nil {
		var body gen.ErrorResponse
		body.Error.Code = gen.ErrorCodeUnauthorized
		body.Error.Message = "Authentication required."
		body.Error.RequestId = requestid.From(ctx)
		return gen.GetAiQuota401JSONResponse{UnauthorizedJSONResponse: gen.UnauthorizedJSONResponse{
			Body: body, Headers: gen.UnauthorizedResponseHeaders{WWWAuthenticate: `Bearer realm="control-contable"`},
		}}, nil
	}
	quota, err := h.quota.State(ctx, userID)
	if err != nil {
		return nil, err
	}
	return gen.GetAiQuota200JSONResponse{Body: gen.AiQuota{
		Scans:       gen.AiQuotaCounter{Used: quota.Scans.Used, Limit: quota.Scans.Limit},
		Advice:      gen.AiQuotaCounter{Used: quota.Advice.Used, Limit: quota.Advice.Limit},
		AccessLevel: gen.AccessLevel(quota.AccessLevel), ResetsAt: quota.ResetsAt,
		UpgradeRequired: quota.UpgradeRequired,
		Consent:         gen.AiConsentState{CurrentVersion: quota.ConsentVersion, Accepted: quota.ConsentAccepted},
	}}, nil
}

// AcceptAiConsent implements PUT /v1/me/ai-consent.
func (h *Handler) AcceptAiConsent(ctx context.Context, request gen.AcceptAiConsentRequestObject) (gen.AcceptAiConsentResponseObject, error) {
	userID, err := principal.UserID(ctx)
	if err != nil {
		var body gen.ErrorResponse
		body.Error.Code = gen.ErrorCodeUnauthorized
		body.Error.Message = "Authentication required."
		body.Error.RequestId = requestid.From(ctx)
		return gen.AcceptAiConsent401JSONResponse{UnauthorizedJSONResponse: gen.UnauthorizedJSONResponse{
			Body:    body,
			Headers: gen.UnauthorizedResponseHeaders{WWWAuthenticate: `Bearer realm="control-contable"`},
		}}, nil
	}
	if h.consent == nil || request.Body == nil {
		if request.Body == nil {
			return nil, apperr.New(apperr.CodeValidationFailed, "One or more fields are invalid.").WithFields(apperr.FieldError{
				Field: "version", Code: "required", Message: "This field is required.",
			})
		}
		return nil, apperr.New(apperr.CodeInternalError, apperr.InternalMessage)
	}
	if err := h.consent.Accept(ctx, userID, request.Body.Version); err != nil {
		return nil, err
	}
	return gen.AcceptAiConsent204Response{}, nil
}
