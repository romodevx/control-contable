// Package aiassisthttp adapts the AI quota use case to the generated HTTP contract.
package aiassisthttp

import (
	"context"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
	"github.com/romodevx/control-contable/backend/internal/platform/requestid"
)

// QuotaStateReader returns the caller's quota summary.
type QuotaStateReader interface {
	State(ctx context.Context, userID string) (usecase.Quota, error)
}

// Handler implements getAiQuota.
type Handler struct{ quota QuotaStateReader }

// NewHandler constructs the quota HTTP adapter.
func NewHandler(quota QuotaStateReader) *Handler { return &Handler{quota: quota} }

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
	}}, nil
}
