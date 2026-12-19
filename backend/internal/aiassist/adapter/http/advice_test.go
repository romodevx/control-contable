package aiassisthttp_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	openapi_types "github.com/oapi-codegen/runtime/types"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/adapter/http/httperr"
	"github.com/romodevx/control-contable/backend/adapter/http/middleware"
	aiassisthttp "github.com/romodevx/control-contable/backend/internal/aiassist/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
)

func TestAdviceHandlerMapsAdviceAndQuota(t *testing.T) {
	category := "servicios_profesionales"
	advisor := &advisorStub{result: usecase.AdviceResult{
		Advice: domain.Advice{Verdict: domain.VerdictDeductible, Reasons: []string{"Razón fija."}, LegalBasis: "LISR", Conditions: []string{"Conserva CFDI"}, Legend: "Leyenda"},
		Source: "rules", SuggestedCategoryCode: &category, Quota: usecase.Quota{Advice: domain.State{Used: 2, Limit: 10}},
	}}
	checker := &taxpayerCheckerStub{}
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	date := openapi_types.Date{Time: time.Date(2026, 12, 12, 0, 0, 0, 0, time.UTC)}
	response, err := aiassisthttp.NewAdviceHandler(advisor, checker, clock.NewSystem()).GetDeductibilityAdvice(ctx, gen.GetDeductibilityAdviceRequestObject{
		Params: gen.GetDeductibilityAdviceParams{IdempotencyKey: "key"},
		Body:   &gen.DeductibilityAdviceRequest{RegimeCode: "612", Description: "Asesoría", AmountCents: 500, PaymentMethod: gen.PaymentMethodTransfer, HasCfdi: true, PaidOn: date},
	})
	require.NoError(t, err)
	mapped, ok := response.(gen.GetDeductibilityAdvice200JSONResponse)
	require.True(t, ok)
	require.Equal(t, gen.Deducible, mapped.Body.Verdict)
	require.Equal(t, gen.Rules, mapped.Body.Source)
	require.Equal(t, &category, mapped.Body.SuggestedCategoryCode)
	require.Equal(t, 2, mapped.Body.Quota.Used)
	require.Equal(t, "user-1", advisor.request.UserID)
	require.Equal(t, "key", advisor.request.IdempotencyKey)
	require.Equal(t, "00000000-0000-0000-0000-000000000000", checker.taxpayerID)
}

func TestAdviceHandlerMapsGroundingFields(t *testing.T) {
	category := "services"
	version := "2027.1"
	link := domain.ActivityRelated
	response, err := aiassisthttp.NewAdviceHandler(&advisorStub{result: usecase.AdviceResult{
		Advice: domain.Advice{
			Verdict:       domain.VerdictDeductible,
			Citations:     []domain.LegalCitation{{ID: "LISR:27:I", Document: "LISR", Reference: "Artículo 27, fracción I", Excerpt: "Texto oficial.", OfficialURL: "https://www.diputados.gob.mx/LeyesBiblio/pdf/LISR.pdf", PublishedOn: time.Date(2026, 11, 13, 0, 0, 0, 0, time.UTC), Origin: "rule"}},
			CorpusVersion: &version, ActivityLink: &link,
		}, Source: "rules_ai", SuggestedCategoryCode: &category,
	}}, &taxpayerCheckerStub{}, clock.NewSystem()).GetDeductibilityAdvice(principal.With(context.Background(), principal.Principal{UserID: "user-1"}), adviceRequestObject())
	require.NoError(t, err)
	mapped := response.(gen.GetDeductibilityAdvice200JSONResponse).Body
	require.NotNil(t, mapped.Citations)
	require.Equal(t, "LISR:27:I", (*mapped.Citations)[0].Id)
	require.Equal(t, &version, mapped.CorpusVersion)
	require.Equal(t, gen.ActivityLink(link), *mapped.ActivityLink)
}

func TestAdviceHandlerRequiresPrincipal(t *testing.T) {
	response, err := aiassisthttp.NewAdviceHandler(&advisorStub{}, &taxpayerCheckerStub{}, clock.NewSystem()).GetDeductibilityAdvice(context.Background(), gen.GetDeductibilityAdviceRequestObject{})
	require.NoError(t, err)
	unauthorized, ok := response.(gen.GetDeductibilityAdvice401JSONResponse)
	require.True(t, ok)
	require.Equal(t, gen.ErrorCodeUnauthorized, unauthorized.Body.Error.Code)
}

func TestAdviceHandlerChecksTaxpayerOwnershipBeforeUseCase(t *testing.T) {
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	advisor := &advisorStub{}
	checker := &taxpayerCheckerStub{err: apperr.New(apperr.CodeNotFound, "Not found.")}
	_, err := aiassisthttp.NewAdviceHandler(advisor, checker, clock.NewSystem()).GetDeductibilityAdvice(ctx, adviceRequestObject())
	require.ErrorIs(t, err, checker.err)
	require.Empty(t, advisor.request.UserID)
}

func TestAdviceHandlerMapsBilledFailuresWithRetryAfter(t *testing.T) {
	for _, tc := range []struct {
		name       string
		err        error
		wantStatus int
		wantCode   gen.ErrorCode
		wantRetry  string
	}{
		{name: "consent", err: usecase.ErrConsentRequired, wantStatus: 403, wantCode: gen.ErrorCodeConsentRequired},
		{name: "idempotency", err: usecase.ErrIdempotencyConflict, wantStatus: 409, wantCode: gen.ErrorCodeIdempotencyConflict},
		{name: "in flight", err: apperr.Wrap(&usecase.ErrRateLimited{RetryAfter: 1500 * time.Millisecond}, apperr.CodeRateLimited, "limited"), wantStatus: 429, wantCode: gen.ErrorCodeRateLimited, wantRetry: "2"},
		{name: "provider", err: domain.ErrUnavailable, wantStatus: 503, wantCode: gen.ErrorCodeUpstreamUnavailable},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
			response, err := aiassisthttp.NewAdviceHandler(&advisorStub{err: tc.err}, &taxpayerCheckerStub{}, clock.NewSystem()).GetDeductibilityAdvice(ctx, adviceRequestObject())
			require.NoError(t, err)
			recorder := httptest.NewRecorder()
			require.NoError(t, response.(interface {
				VisitGetDeductibilityAdviceResponse(http.ResponseWriter) error
			}).VisitGetDeductibilityAdviceResponse(recorder))
			require.Equal(t, tc.wantStatus, recorder.Code)
			require.Contains(t, recorder.Body.String(), string(tc.wantCode))
			if tc.wantRetry != "" {
				require.Equal(t, tc.wantRetry, recorder.Header().Get("Retry-After"))
			}
		})
	}
}

func TestAdviceResponsesMatchOpenAPI(t *testing.T) {
	contract := contracttest.Load(t)
	for _, tc := range []struct {
		name       string
		result     usecase.AdviceResult
		advisorErr error
		status     int
		code       apperr.Code
	}{
		{name: "rules success", result: rulesAdviceResult("rules"), status: http.StatusOK},
		{name: "AI success", result: rulesAdviceResult("rules_ai"), status: http.StatusOK},
		{name: "invalid input", advisorErr: apperr.New(apperr.CodeValidationFailed, "One or more fields are invalid."), status: http.StatusBadRequest, code: apperr.CodeValidationFailed},
		{name: "consent required", advisorErr: usecase.ErrConsentRequired, status: http.StatusForbidden, code: apperr.CodeConsentRequired},
		{name: "flag OFF", advisorErr: apperr.New(apperr.CodeNotFound, "Not found."), status: http.StatusNotFound, code: apperr.CodeNotFound},
		{name: "key reused", advisorErr: usecase.ErrIdempotencyConflict, status: http.StatusConflict, code: apperr.CodeIdempotencyConflict},
		{name: "rate limited", advisorErr: apperr.Wrap(&usecase.ErrRateLimited{RetryAfter: time.Second}, apperr.CodeRateLimited, "limited"), status: http.StatusTooManyRequests, code: apperr.CodeRateLimited},
		{name: "quota exhausted", advisorErr: apperr.Wrap(&usecase.QuotaExhaustedError{}, apperr.CodeQuotaExhausted, "quota"), status: http.StatusTooManyRequests, code: apperr.CodeQuotaExhausted},
		{name: "provider unavailable", advisorErr: domain.ErrUnavailable, status: http.StatusServiceUnavailable, code: apperr.CodeUpstreamUnavailable},
	} {
		t.Run(tc.name, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodPost, "/v1/taxpayers/00000000-0000-0000-0000-000000000000/deductibility-advice", strings.NewReader(`{"regime_code":"612","category_code":"servicios_profesionales","description":"Asesoría contable","amount_cents":125000,"payment_method":"transfer","has_cfdi":true,"paid_on":"2026-09-12"}`))
			request.Header.Set("Content-Type", "application/json")
			request.Header.Set("Idempotency-Key", "contract-key")
			recorder := httptest.NewRecorder()
			var handler http.Handler
			if tc.name == "flag OFF" {
				handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _ = httperr.Write(w, r, apperr.Mapper{}, tc.advisorErr) })
			} else {
				advice := aiassisthttp.NewAdviceHandler(&advisorStub{result: tc.result, err: tc.advisorErr}, &taxpayerCheckerStub{}, clock.NewSystem())
				handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
					ctx := principal.With(r.Context(), principal.Principal{UserID: "user-1"})
					response, err := advice.GetDeductibilityAdvice(ctx, adviceRequestObject())
					if err != nil {
						_ = httperr.Write(w, r, apperr.Mapper{}, err)
						return
					}
					_ = response.VisitGetDeductibilityAdviceResponse(w)
				})
			}
			middleware.NoStore(handler).ServeHTTP(recorder, request)
			require.Equal(t, tc.status, recorder.Code, recorder.Body.String())
			if tc.code != "" {
				require.Contains(t, recorder.Body.String(), string(tc.code))
			}
			contract.Validate(t, request, recorder)
		})
	}
}

func rulesAdviceResult(source string) usecase.AdviceResult {
	category := "servicios_profesionales"
	return usecase.AdviceResult{Advice: domain.Advice{Verdict: domain.VerdictDeductible, Reasons: []string{"El gasto corresponde a una categoría deducible en tu régimen y cuenta con CFDI."}, LegalBasis: "LISR", Conditions: []string{"Conserva el CFDI y el comprobante de pago."}, Legend: "Esto es un aproximado. No todos los gastos aplican para tu giro comercial."}, Source: source, SuggestedCategoryCode: &category, Quota: usecase.Quota{Advice: domain.State{Used: 1, Limit: 10}}}
}

func adviceRequestObject() gen.GetDeductibilityAdviceRequestObject {
	return gen.GetDeductibilityAdviceRequestObject{Params: gen.GetDeductibilityAdviceParams{IdempotencyKey: "key"}, Body: &gen.DeductibilityAdviceRequest{PaidOn: openapi_types.Date{Time: time.Date(2026, 12, 12, 0, 0, 0, 0, time.UTC)}}}
}

type advisorStub struct {
	request usecase.AdviceRequest
	result  usecase.AdviceResult
	err     error
}

func (s *advisorStub) Advise(_ context.Context, request usecase.AdviceRequest) (usecase.AdviceResult, error) {
	s.request = request
	return s.result, s.err
}

type taxpayerCheckerStub struct {
	taxpayerID string
	err        error
}

func (s *taxpayerCheckerStub) CheckTaxpayer(_ context.Context, _, taxpayerID string) error {
	s.taxpayerID = taxpayerID
	return s.err
}
