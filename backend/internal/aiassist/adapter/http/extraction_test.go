package aiassisthttp_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"mime/multipart"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	aiassisthttp "github.com/romodevx/control-contable/backend/internal/aiassist/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/upload"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

func TestCreateDocumentExtractionMapsErrors(t *testing.T) {
	now := quotaTestNow()
	tests := []struct {
		name       string
		err        error
		code       string
		status     int
		retryAfter string
	}{
		{name: "unsupported", err: domain.ErrUnsupportedFile, code: "unsupported_file", status: 400},
		{name: "too large", err: domain.ErrPayloadTooLarge, code: "payload_too_large", status: 413},
		{name: "consent", err: usecase.ErrConsentRequired, code: "consent_required", status: 403},
		{name: "idempotency", err: usecase.ErrIdempotencyConflict, code: "idempotency_conflict", status: 409},
		{name: "unreadable", err: domain.ErrNotReadable, code: "not_readable", status: 422},
		{name: "rate limited rounds up", err: &usecase.ErrRateLimited{RetryAfter: 100 * time.Millisecond}, code: "rate_limited", status: 429, retryAfter: "1"},
		{name: "quota reset countdown", err: quotaError(t, access.LevelPro, now), code: "quota_exhausted", status: 429, retryAfter: "10"},
		{name: "quota missing reset defaults one day", err: quotaError(t, access.LevelTrial, now), code: "quota_exhausted", status: 429, retryAfter: "86400"},
		{name: "read only quota has no reset", err: quotaError(t, access.LevelReadOnly, now), code: "quota_exhausted", status: 429, retryAfter: "86400"},
		{name: "unavailable", err: domain.ErrUnavailable, code: "upstream_unavailable", status: 503},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			h := newExtractionHandler(extractorFake{err: tt.err})
			response, err := h.CreateDocumentExtraction(authenticatedContext(), extractionRequest(t, multipartBody(t, "file", []byte("x"))))
			require.NoError(t, err)
			recorder := httptest.NewRecorder()
			require.NoError(t, response.VisitCreateDocumentExtractionResponse(recorder))
			require.Equal(t, tt.status, recorder.Code)
			require.Equal(t, "no-store", recorder.Header().Get("Cache-Control"))
			if tt.retryAfter != "" {
				require.Equal(t, tt.retryAfter, recorder.Header().Get("Retry-After"))
			}
			var body struct {
				Error struct {
					Code string `json:"code"`
				} `json:"error"`
			}
			require.NoError(t, json.Unmarshal(recorder.Body.Bytes(), &body))
			require.Equal(t, tt.code, body.Error.Code)
		})
	}
}

func TestCreateDocumentExtractionMapsDraftAndNullFields(t *testing.T) {
	value := "Proveedor"
	quotaReset := time.Date(2027, 1, 1, 0, 0, 0, 0, time.UTC)
	result := usecase.Extraction{
		Source: "xml", Direction: "expense",
		Draft:    domain.Draft{IssuerName: domain.DraftString{Value: &value, Confidence: 0.9}, TotalCents: domain.DraftCents{Confidence: 0.4}},
		Warnings: []domain.Warning{{Code: "low_confidence", Field: "total_cents", Message: "Revisa este importe."}},
		Quota:    usecase.Quota{Scans: domain.State{Used: 2, Limit: 10}, AccessLevel: access.LevelPro, ResetsAt: &quotaReset},
	}
	fake := extractorFake{result: result}
	response, err := newExtractionHandler(fake).CreateDocumentExtraction(authenticatedContext(), extractionRequest(t, multipartBody(t, "file", []byte("<xml/>"))))
	require.NoError(t, err)
	created, ok := response.(gen.CreateDocumentExtraction200JSONResponse)
	require.True(t, ok)
	require.Equal(t, "no-store", *created.Headers.CacheControl)
	require.Equal(t, gen.DocumentDraftSource("xml"), created.Body.Source)
	require.Equal(t, gen.DocumentDraftDirection("expense"), created.Body.Direction)
	require.Equal(t, "Proveedor", *created.Body.Fields.IssuerName.Value)
	require.Nil(t, created.Body.Fields.TotalCents.Value)
	require.Nil(t, created.Body.SuggestedCategoryCode)
	require.Equal(t, "low_confidence", string(created.Body.Warnings[0].Code))
	require.Equal(t, 2, created.Body.Quota.Used)
}

func TestCreateDocumentExtractionRejectsExtraOrWrongMultipartParts(t *testing.T) {
	for _, parts := range [][]multipartPart{
		{{name: "file", data: []byte("a")}, {name: "other", data: []byte("b")}},
		{{name: "other", data: []byte("a")}},
	} {
		response, err := newExtractionHandler(extractorFake{}).CreateDocumentExtraction(authenticatedContext(), extractionRequest(t, multipartParts(t, parts...)))
		require.NoError(t, err)
		recorder := httptest.NewRecorder()
		require.NoError(t, response.VisitCreateDocumentExtractionResponse(recorder))
		require.Equal(t, 400, recorder.Code)
	}
}

func TestCreateDocumentExtractionRejectsOversizedMultipartPart(t *testing.T) {
	data := bytes.Repeat([]byte("x"), upload.MaxUploadBytes+1)
	response, err := newExtractionHandler(extractorFake{}).CreateDocumentExtraction(authenticatedContext(), extractionRequest(t, multipartBody(t, "file", data)))
	require.NoError(t, err)
	recorder := httptest.NewRecorder()
	require.NoError(t, response.VisitCreateDocumentExtractionResponse(recorder))
	require.Equal(t, 413, recorder.Code)
}

type extractorFake struct {
	result usecase.Extraction
	err    error
}

type taxpayerCheckerFake struct{}

func (taxpayerCheckerFake) CheckTaxpayer(context.Context, string, string) error { return nil }

func newExtractionHandler(extractor aiassisthttp.Extractor) *aiassisthttp.ExtractionHandler {
	return aiassisthttp.NewExtractionHandler(aiassisthttp.ExtractionDependencies{Extractor: extractor, Taxpayers: taxpayerCheckerFake{}, Clock: clock.NewFixed(quotaTestNow())})
}

func quotaTestNow() time.Time {
	return time.Date(2026, 12, 31, 23, 59, 50, 500_000_000, clock.Location())
}

func (f extractorFake) Extract(context.Context, usecase.ExtractRequest) (usecase.Extraction, error) {
	return f.result, f.err
}

func authenticatedContext() context.Context {
	return principal.With(context.Background(), principal.Principal{UserID: "user-1"})
}

func extractionRequest(t *testing.T, body *multipart.Reader) gen.CreateDocumentExtractionRequestObject {
	t.Helper()
	return gen.CreateDocumentExtractionRequestObject{TaxpayerId: uuid.MustParse("0190f2a4-7c1e-7b3a-9d2e-4f5a6b7c8d9e"), Params: gen.CreateDocumentExtractionParams{IdempotencyKey: "key-1"}, Body: body}
}

type multipartPart struct {
	name string
	data []byte
}

func multipartBody(t *testing.T, name string, data []byte) *multipart.Reader {
	t.Helper()
	return multipartParts(t, multipartPart{name: name, data: data})
}

func multipartParts(t *testing.T, parts ...multipartPart) *multipart.Reader {
	t.Helper()
	var body bytes.Buffer
	writer := multipart.NewWriter(&body)
	for _, part := range parts {
		file, err := writer.CreateFormFile(part.name, "private-name.xml")
		require.NoError(t, err)
		_, err = file.Write(part.data)
		require.NoError(t, err)
	}
	require.NoError(t, writer.Close())
	return multipart.NewReader(strings.NewReader(body.String()), writer.Boundary())
}

func quotaError(t *testing.T, level access.Level, now time.Time) error {
	t.Helper()
	service, err := usecase.NewQuotaService(quotaTestTx{}, quotaTestLedger{}, quotaTestAccess{level: level}, quotaTestConsent{}, domain.QuotaPolicy{
		Location: clock.Location(), TrialScanLimit: 1, PaidScanLimit: 1, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100,
	}, clock.NewFixed(now), slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	_, err = service.Run(context.Background(), "user-1", domain.KindScan, "request", func(context.Context) (usecase.ProviderResult, error) {
		t.Fatal("provider must not run when quota is exhausted")
		return usecase.ProviderResult{}, nil
	})
	require.ErrorIs(t, err, usecase.ErrQuotaExhausted)
	var exhausted *usecase.QuotaExhaustedError
	require.ErrorAs(t, err, &exhausted)
	var appError *apperr.Error
	require.True(t, errors.As(err, &appError))
	require.Equal(t, apperr.CodeQuotaExhausted, appError.Code)
	return err
}

type quotaTestTx struct{}

func (quotaTestTx) ReadWrite(ctx context.Context, _ string, work tx.Work) error { return work(ctx) }
func (quotaTestTx) ReadOnly(ctx context.Context, _ string, work tx.Work) error  { return work(ctx) }

type quotaTestLedger struct{}

func (quotaTestLedger) LockUser(context.Context, string) error { return nil }
func (quotaTestLedger) CountOK(context.Context, string, domain.Kind, *time.Time) (int, error) {
	return 1, nil
}
func (quotaTestLedger) CountBilledSince(context.Context, string, time.Time) (int, error) {
	return 0, nil
}
func (quotaTestLedger) CostSince(context.Context, string, time.Time) (int64, error) { return 0, nil }
func (quotaTestLedger) GlobalCostOn(context.Context, time.Time) (int64, error)      { return 0, nil }
func (quotaTestLedger) Insert(context.Context, usecase.UsageRecord) error           { return nil }

type quotaTestAccess struct{ level access.Level }

func (a quotaTestAccess) View(context.Context, string) (access.View, error) {
	return access.View{Level: a.level}, nil
}

type quotaTestConsent struct{}

func (quotaTestConsent) ConsentState(context.Context, string) (string, bool, error) {
	return "v1", false, nil
}
