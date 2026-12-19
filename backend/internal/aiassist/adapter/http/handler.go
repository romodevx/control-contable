// Package aiassisthttp adapts the AI quota use case to the generated HTTP contract.
package aiassisthttp

import (
	"context"
	"errors"
	"io"
	"mime/multipart"
	"time"

	openapi_types "github.com/oapi-codegen/runtime/types"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/upload"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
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

// ConsentWithdrawer marks the authenticated user's AI consent as withdrawn.
type ConsentWithdrawer interface {
	Withdraw(ctx context.Context, userID string) error
}

// ConsentManager supports accepting and withdrawing the configured AI notice.
type ConsentManager interface {
	ConsentAcceptor
	ConsentWithdrawer
}

// Extractor processes an upload into a draft without persisting its bytes.
type Extractor interface {
	Extract(ctx context.Context, request usecase.ExtractRequest) (usecase.Extraction, error)
}

// TaxpayerChecker verifies ownership before the request body is consumed.
type TaxpayerChecker interface {
	CheckTaxpayer(ctx context.Context, userID, taxpayerID string) error
}

// Handler implements the AI quota and consent HTTP operations.
type Handler struct {
	quota      QuotaStateReader
	consent    ConsentAcceptor
	withdrawer ConsentWithdrawer
}

// NewHandler constructs the quota HTTP adapter.
func NewHandler(quota QuotaStateReader, consent ConsentManager) *Handler {
	return &Handler{quota: quota, consent: consent, withdrawer: consent}
}

// ExtractionDependencies configures document extraction on the shared handler.
type ExtractionDependencies struct {
	Extractor Extractor
	Taxpayers TaxpayerChecker
	Clock     clock.Clock
}

// ExtractionHandler implements document extraction independently from the
// existing quota and consent operations until contract coverage is added.
type ExtractionHandler struct {
	extractor Extractor
	taxpayers TaxpayerChecker
	clock     clock.Clock
}

// NewExtractionHandler builds the document extraction adapter.
func NewExtractionHandler(deps ExtractionDependencies) *ExtractionHandler {
	if deps.Clock == nil {
		deps.Clock = clock.NewSystem()
	}
	return &ExtractionHandler{extractor: deps.Extractor, taxpayers: deps.Taxpayers, clock: deps.Clock}
}

// CreateDocumentExtraction implements POST /v1/taxpayers/{taxpayerId}/document-extractions.
func (h *ExtractionHandler) CreateDocumentExtraction(ctx context.Context, request gen.CreateDocumentExtractionRequestObject) (gen.CreateDocumentExtractionResponseObject, error) {
	userID, err := principal.UserID(ctx)
	if err != nil {
		return gen.CreateDocumentExtraction401JSONResponse{UnauthorizedJSONResponse: gen.UnauthorizedJSONResponse{
			Body:    errorResponse(ctx, gen.ErrorCodeUnauthorized, "Authentication required."),
			Headers: gen.UnauthorizedResponseHeaders{WWWAuthenticate: `Bearer realm="control-contable"`},
		}}, nil
	}
	if h.extractor == nil || h.taxpayers == nil {
		return nil, apperr.New(apperr.CodeInternalError, apperr.InternalMessage)
	}
	if err := h.taxpayers.CheckTaxpayer(ctx, userID, request.TaxpayerId.String()); err != nil {
		return nil, err
	}
	data, err := readUpload(request.Body)
	if err != nil {
		response := extractionError(ctx, err, h.clock.Now())
		if response == nil {
			return nil, err
		}
		return response, nil
	}
	result, err := h.extractor.Extract(ctx, usecase.ExtractRequest{
		UserID: userID, TaxpayerID: request.TaxpayerId.String(), IdempotencyKey: request.Params.IdempotencyKey,
		Bytes: data, RequestID: requestid.From(ctx),
	})
	if err != nil {
		response := extractionError(ctx, err, h.clock.Now())
		if response == nil {
			return nil, err
		}
		return response, nil
	}
	cache := "no-store"
	return gen.CreateDocumentExtraction200JSONResponse{Body: toDocumentDraft(result), Headers: gen.CreateDocumentExtraction200ResponseHeaders{CacheControl: &cache}}, nil
}

func readUpload(reader *multipart.Reader) ([]byte, error) {
	if reader == nil {
		return nil, domain.ErrUnsupportedFile
	}
	part, err := reader.NextPart()
	if err != nil || part.FormName() != "file" {
		return nil, domain.ErrUnsupportedFile
	}
	data, err := io.ReadAll(io.LimitReader(part, int64(upload.MaxUploadBytes)+1))
	_ = part.Close()
	if err != nil {
		return nil, domain.ErrUnsupportedFile
	}
	if len(data) > upload.MaxUploadBytes {
		return nil, domain.ErrPayloadTooLarge
	}
	if _, err := reader.NextPart(); err == nil {
		return nil, domain.ErrUnsupportedFile
	} else if !errors.Is(err, io.EOF) {
		return nil, domain.ErrUnsupportedFile
	}
	return data, nil
}

func toDocumentDraft(result usecase.Extraction) gen.DocumentDraft {
	return gen.DocumentDraft{
		Source: gen.DocumentDraftSource(result.Source), Direction: gen.DocumentDraftDirection(result.Direction),
		Fields: gen.DocumentDraftFields{
			IssuedOn:  &gen.DraftDate{Value: dateValue(result.Draft.IssuedOn.Value), Confidence: float32(result.Draft.IssuedOn.Confidence)},
			IssuerRfc: draftString(result.Draft.IssuerRFC), IssuerName: draftString(result.Draft.IssuerName),
			ReceiverRfc: draftString(result.Draft.ReceiverRFC), ReceiverName: draftString(result.Draft.ReceiverName),
			CfdiUuid: draftString(result.Draft.CFDIUUID), PaymentMethod: draftString(result.Draft.PaymentMethod),
			SubtotalCents: draftCents(result.Draft.SubtotalCents), IvaCents: draftCents(result.Draft.IVACents),
			IsrWithheldCents: draftCents(result.Draft.ISRWithheldCents), IvaWithheldCents: draftCents(result.Draft.IVAWithheldCents),
			TotalCents: draftCents(result.Draft.TotalCents),
		}, SuggestedCategoryCode: result.Draft.SuggestedCategoryCode,
		Warnings: documentWarnings(result.Warnings),
		Quota:    gen.AiQuotaState{Used: result.Quota.Scans.Used, Limit: result.Quota.Scans.Limit, ResetsAt: result.Quota.Scans.ResetsAt, UpgradeRequired: result.Quota.Scans.UpgradeRequired},
	}
}

func draftString(value domain.DraftString) *gen.DraftString {
	return &gen.DraftString{Value: value.Value, Confidence: float32(value.Confidence)}
}

func draftCents(value domain.DraftCents) *gen.DraftCents {
	return &gen.DraftCents{Value: value.Value, Confidence: float32(value.Confidence)}
}

func dateValue(value *string) *openapi_types.Date {
	if value == nil {
		return nil
	}
	parsed, err := time.Parse("2006-01-02", *value)
	if err != nil {
		return nil
	}
	date := openapi_types.Date{Time: parsed}
	return &date
}

func documentWarnings(warnings []domain.Warning) []gen.DocumentDraftWarning {
	result := make([]gen.DocumentDraftWarning, 0, len(warnings))
	for _, warning := range warnings {
		var field *string
		if warning.Field != "" {
			value := warning.Field
			field = &value
		}
		result = append(result, gen.DocumentDraftWarning{Code: gen.WarningCode(warning.Code), Field: field, Message: warning.Message})
	}
	return result
}

func extractionError(ctx context.Context, err error, now time.Time) gen.CreateDocumentExtractionResponseObject {
	code, message, status, retry := gen.ErrorCodeUnsupportedFile, "Unsupported file.", 400, 0
	var limited *usecase.ErrRateLimited
	switch {
	case errors.Is(err, domain.ErrUnsupportedFile):
	case errors.Is(err, domain.ErrPayloadTooLarge):
		code, message, status = gen.ErrorCodePayloadTooLarge, "File is too large.", 413
	case errors.Is(err, usecase.ErrConsentRequired):
		code, message, status = gen.ErrorCodeConsentRequired, "Accept the current AI notice before processing.", 403
	case errors.Is(err, usecase.ErrIdempotencyConflict):
		code, message, status = gen.ErrorCodeIdempotencyConflict, "This key was already used. Send a new key to scan again.", 409
	case errors.Is(err, domain.ErrNotReadable):
		code, message, status = gen.ErrorCodeNotReadable, "Could not read the document.", 422
	case errors.Is(err, usecase.ErrGlobalCostCapReached):
		code, message, status = gen.ErrorCodeUpstreamUnavailable, "Service temporarily unavailable.", 503
	case errors.Is(err, usecase.ErrQuotaExhausted):
		code, message, status, retry = gen.ErrorCodeQuotaExhausted, "AI quota exhausted.", 429, quotaRetryAfter(err, now)
	case errors.As(err, &limited):
		code, message, status, retry = gen.ErrorCodeRateLimited, "Too many requests.", 429, max(int((limited.RetryAfter+time.Second-1)/time.Second), 1)
	case errors.Is(err, domain.ErrUnavailable):
		code, message, status = gen.ErrorCodeUpstreamUnavailable, "Service temporarily unavailable.", 503
	default:
		return nil
	}
	body := errorResponse(ctx, code, message)
	cache := "no-store"
	switch status {
	case 400:
		return gen.CreateDocumentExtraction400JSONResponse{Body: body, Headers: gen.CreateDocumentExtraction400ResponseHeaders{CacheControl: &cache}}
	case 403:
		return gen.CreateDocumentExtraction403JSONResponse{Body: body, Headers: gen.CreateDocumentExtraction403ResponseHeaders{CacheControl: &cache}}
	case 409:
		return gen.CreateDocumentExtraction409JSONResponse{Body: body, Headers: gen.CreateDocumentExtraction409ResponseHeaders{CacheControl: &cache}}
	case 413:
		return gen.CreateDocumentExtraction413JSONResponse{Body: body, Headers: gen.CreateDocumentExtraction413ResponseHeaders{CacheControl: &cache}}
	case 422:
		return gen.CreateDocumentExtraction422JSONResponse{Body: body, Headers: gen.CreateDocumentExtraction422ResponseHeaders{CacheControl: &cache}}
	case 429:
		return gen.CreateDocumentExtraction429JSONResponse{Body: body, Headers: gen.CreateDocumentExtraction429ResponseHeaders{CacheControl: &cache, RetryAfter: retry}}
	default:
		return gen.CreateDocumentExtraction503JSONResponse{Body: body, Headers: gen.CreateDocumentExtraction503ResponseHeaders{CacheControl: &cache}}
	}
}

func errorResponse(ctx context.Context, code gen.ErrorCode, message string) gen.ErrorResponse {
	var body gen.ErrorResponse
	body.Error.Code = code
	body.Error.Message = message
	body.Error.RequestId = requestid.From(ctx)
	return body
}

func quotaRetryAfter(err error, now time.Time) int {
	var exhausted *usecase.QuotaExhaustedError
	if !errors.As(err, &exhausted) || exhausted.ResetsAt == nil {
		return 86400
	}
	remaining := exhausted.ResetsAt.Sub(now)
	if remaining <= 0 {
		return 1
	}
	return max(int((remaining+time.Second-1)/time.Second), 1)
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

// WithdrawAiConsent implements DELETE /v1/me/ai-consent.
func (h *Handler) WithdrawAiConsent(ctx context.Context, _ gen.WithdrawAiConsentRequestObject) (gen.WithdrawAiConsentResponseObject, error) {
	userID, err := principal.UserID(ctx)
	if err != nil {
		return gen.WithdrawAiConsent401JSONResponse{UnauthorizedJSONResponse: gen.UnauthorizedJSONResponse{
			Body:    errorResponse(ctx, gen.ErrorCodeUnauthorized, "Authentication required."),
			Headers: gen.UnauthorizedResponseHeaders{WWWAuthenticate: `Bearer realm="control-contable"`},
		}}, nil
	}
	if h.withdrawer == nil {
		return nil, apperr.New(apperr.CodeInternalError, apperr.InternalMessage)
	}
	if err := h.withdrawer.Withdraw(ctx, userID); err != nil {
		return nil, err
	}
	cache := "no-store"
	return gen.WithdrawAiConsent204Response{Headers: gen.WithdrawAiConsent204ResponseHeaders{CacheControl: &cache}}, nil
}
