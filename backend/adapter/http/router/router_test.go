package router_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"strings"
	"testing"

	"github.com/getkin/kin-openapi/openapi3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/adapter/http/httperr"
	"github.com/romodevx/control-contable/backend/adapter/http/router"
	"github.com/romodevx/control-contable/backend/adapter/http/router/routertest"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/logging"
)

const (
	validTaxpayer = "0199d4a2-7c1e-7b3a-9f10-2c5e8a1b4d01"
	incomesURL    = "/v1/taxpayers/" + validTaxpayer + "/incomes?period=2026-09"
	validLogin    = `{"email":"ana@example.mx","password":"x"}`

	validNewPassword = "correct-horse-battery"
	termsAccepted    = `{"kind":"terms","version":"2026-10-01"}`
	privacyAccepted  = `{"kind":"privacy_notice_integral","version":"2026-10-01"}`
)

// fakeAPI implements only the operations the tests probe; any other
// operation would hit the nil embedded interface.
type fakeAPI struct {
	gen.StrictServerInterface
	calls           *[]string
	loginBody       *gen.LoginJSONRequestBody
	incomeErr       error
	extractionCalls *int
}

func (f fakeAPI) GetHealth(context.Context, gen.GetHealthRequestObject) (gen.GetHealthResponseObject, error) {
	*f.calls = append(*f.calls, "getHealth")
	return gen.GetHealth200JSONResponse{Body: gen.HealthStatus{Status: gen.HealthStatusStatusOk, Database: gen.HealthStatusDatabaseOk, Version: "t"}}, nil
}

func (f fakeAPI) Login(_ context.Context, req gen.LoginRequestObject) (gen.LoginResponseObject, error) {
	*f.calls = append(*f.calls, "login")
	*f.loginBody = *req.Body
	return gen.Login401JSONResponse{}, nil
}

func (f fakeAPI) ListIncomes(context.Context, gen.ListIncomesRequestObject) (gen.ListIncomesResponseObject, error) {
	*f.calls = append(*f.calls, "listIncomes")
	return nil, f.incomeErr
}

func (f fakeAPI) ReceiveRevenueCatWebhook(context.Context, gen.ReceiveRevenueCatWebhookRequestObject) (gen.ReceiveRevenueCatWebhookResponseObject, error) {
	*f.calls = append(*f.calls, "receiveRevenueCatWebhook")
	return gen.ReceiveRevenueCatWebhook200Response{}, nil
}

func (f fakeAPI) SyncSubscription(context.Context, gen.SyncSubscriptionRequestObject) (gen.SyncSubscriptionResponseObject, error) {
	*f.calls = append(*f.calls, "syncSubscription")
	return gen.SyncSubscription200JSONResponse{}, nil
}

func (f fakeAPI) CreateDocumentExtraction(_ context.Context, req gen.CreateDocumentExtractionRequestObject) (gen.CreateDocumentExtractionResponseObject, error) {
	*f.extractionCalls++
	part, err := req.Body.NextPart()
	if err != nil {
		return extractionBadRequest("unsupported_file"), nil
	}
	data, err := io.ReadAll(part)
	if err != nil {
		return extractionBadRequest("unsupported_file"), nil
	}
	if len(data) < 2 || data[0] != 0xff || data[1] != 0xd8 {
		return extractionBadRequest("unsupported_file"), nil
	}
	if _, err := req.Body.NextPart(); err == nil {
		return extractionBadRequest("unsupported_file"), nil
	}
	return gen.CreateDocumentExtraction200JSONResponse{}, nil
}

func extractionBadRequest(code string) gen.CreateDocumentExtraction400JSONResponse {
	var body gen.ErrorResponse
	body.Error.Code = gen.ErrorCode(code)
	body.Error.Message = "Unsupported file."
	return gen.CreateDocumentExtraction400JSONResponse{Body: body}
}

type flagSet map[string]bool

func (f flagSet) Enabled(_ context.Context, module string) bool { return f[module] }

// recordingAuthn records every request it sees and rejects them when deny.
type recordingAuthn struct {
	deny  bool
	paths *[]string
}

func (a recordingAuthn) Authenticate(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		*a.paths = append(*a.paths, r.URL.Path)
		if a.deny {
			_ = httperr.Write(w, r, apperr.Mapper{}, apperr.New(apperr.CodeUnauthorized, "Authentication required."))
			return
		}
		next.ServeHTTP(w, r)
	})
}

type harness struct {
	handler         http.Handler
	calls           []string
	authnSeen       []string
	loginBody       gen.LoginJSONRequestBody
	extractionCalls int
	logs            bytes.Buffer
}

type setup struct {
	flags               flagSet
	denyAuthn           bool
	incomeErr           error
	maxBody             int64
	operationBodyLimits map[string]int64
	notBuilt            []string
	bodyless            []string
}

func newHarness(t testing.TB, s setup) *harness {
	t.Helper()
	spec, err := gen.GetSpec()
	require.NoError(t, err)
	h := &harness{}
	api := fakeAPI{calls: &h.calls, loginBody: &h.loginBody, incomeErr: s.incomeErr, extractionCalls: &h.extractionCalls}
	h.handler, err = router.New(api, spec, router.Options{
		Flags:               s.flags,
		Authenticators:      routertest.Authenticators(recordingAuthn{deny: s.denyAuthn, paths: &h.authnSeen}),
		Logger:              logging.New(&h.logs, nil),
		MaxBodyBytes:        s.maxBody,
		OperationBodyLimits: s.operationBodyLimits,
		NotBuilt:            s.notBuilt,
		BodylessOperations:  s.bodyless,
	})
	require.NoError(t, err)
	return h
}

func TestCreateDocumentExtractionRouterValidatesMultipartAtRoute(t *testing.T) {
	t.Run("valid multipart reaches handler", func(t *testing.T) {
		h := newHarness(t, setup{flags: flagSet{"module_aiassist": true}, operationBodyLimits: map[string]int64{"createDocumentExtraction": 5<<20 + 64<<10}})
		body, contentType := extractionMultipart(t, multipartTestPart{name: "file", contentType: "image/jpeg", data: []byte{0xff, 0xd8, 0xff}})
		rec := h.doMultipart(body, contentType, true)
		require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
		require.Equal(t, 1, h.extractionCalls)
	})
	t.Run("oversized body is problem json before handler", func(t *testing.T) {
		h := newHarness(t, setup{flags: flagSet{"module_aiassist": true}, operationBodyLimits: map[string]int64{"createDocumentExtraction": 5<<20 + 64<<10}})
		body, contentType := extractionMultipart(t, multipartTestPart{name: "file", contentType: "application/octet-stream", data: bytes.Repeat([]byte("x"), 6<<20)})
		rec := h.doMultipart(body, contentType, true)
		require.Equal(t, http.StatusRequestEntityTooLarge, rec.Code)
		require.Equal(t, "application/json", rec.Header().Get("Content-Type"))
		require.Contains(t, rec.Body.String(), `"code":"payload_too_large"`)
		require.Zero(t, h.extractionCalls)
	})
	t.Run("octet stream file part reaches handler", func(t *testing.T) {
		h := newHarness(t, setup{flags: flagSet{"module_aiassist": true}, operationBodyLimits: map[string]int64{"createDocumentExtraction": 5<<20 + 64<<10}})
		body, contentType := extractionMultipart(t, multipartTestPart{name: "file", contentType: "application/octet-stream", data: []byte{0xff, 0xd8, 0xff}})
		rec := h.doMultipart(body, contentType, true)
		require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
		require.Equal(t, 1, h.extractionCalls)
	})
	t.Run("two parts are rejected by handler", func(t *testing.T) {
		h := newHarness(t, setup{flags: flagSet{"module_aiassist": true}, operationBodyLimits: map[string]int64{"createDocumentExtraction": 5<<20 + 64<<10}})
		body, contentType := extractionMultipart(t,
			multipartTestPart{name: "file", contentType: "application/octet-stream", data: []byte{0xff, 0xd8, 0xff}},
			multipartTestPart{name: "other", contentType: "application/octet-stream", data: []byte("x")},
		)
		rec := h.doMultipart(body, contentType, true)
		require.Equal(t, http.StatusBadRequest, rec.Code)
		require.Contains(t, rec.Body.String(), `"code":"unsupported_file"`)
		require.Equal(t, 1, h.extractionCalls)
	})
	t.Run("text bytes are sniffed as unsupported", func(t *testing.T) {
		h := newHarness(t, setup{flags: flagSet{"module_aiassist": true}, operationBodyLimits: map[string]int64{"createDocumentExtraction": 5<<20 + 64<<10}})
		body, contentType := extractionMultipart(t, multipartTestPart{name: "file", contentType: "application/octet-stream", data: []byte("not an image")})
		rec := h.doMultipart(body, contentType, true)
		require.Equal(t, http.StatusBadRequest, rec.Code)
		require.Contains(t, rec.Body.String(), `"code":"unsupported_file"`)
		require.Equal(t, 1, h.extractionCalls)
	})
	t.Run("missing idempotency key is contract validation error", func(t *testing.T) {
		h := newHarness(t, setup{flags: flagSet{"module_aiassist": true}, operationBodyLimits: map[string]int64{"createDocumentExtraction": 5<<20 + 64<<10}})
		body, contentType := extractionMultipart(t, multipartTestPart{name: "file", contentType: "application/octet-stream", data: []byte("jpeg")})
		rec := h.doMultipart(body, contentType, false)
		require.Equal(t, http.StatusBadRequest, rec.Code)
		require.Contains(t, rec.Body.String(), `"code":"validation_failed"`)
		require.Zero(t, h.extractionCalls)
	})
}

type multipartTestPart struct {
	name, contentType string
	data              []byte
}

func extractionMultipart(t *testing.T, parts ...multipartTestPart) ([]byte, string) {
	t.Helper()
	var body bytes.Buffer
	writer := multipart.NewWriter(&body)
	for _, part := range parts {
		header := make(textproto.MIMEHeader)
		header.Set("Content-Disposition", fmt.Sprintf(`form-data; name="%s"; filename="upload.bin"`, part.name))
		header.Set("Content-Type", part.contentType)
		w, err := writer.CreatePart(header)
		require.NoError(t, err)
		_, err = w.Write(part.data)
		require.NoError(t, err)
	}
	require.NoError(t, writer.Close())
	return body.Bytes(), writer.FormDataContentType()
}

func (h *harness) doMultipart(body []byte, contentType string, includeIdempotency bool) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/v1/taxpayers/"+validTaxpayer+"/document-extractions", bytes.NewReader(body))
	req.Header.Set("Content-Type", contentType)
	if includeIdempotency {
		req.Header.Set("Idempotency-Key", "router-test-key")
	}
	rec := httptest.NewRecorder()
	h.handler.ServeHTTP(rec, req)
	return rec
}

func TestOperationBodyLimitOverridesDefault(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{"module_auth": true}, maxBody: 1 << 20, operationBodyLimits: map[string]int64{"login": 4}})
	rec := h.do(http.MethodPost, "/v1/auth/login", validLogin)
	assert.Equal(t, http.StatusRequestEntityTooLarge, rec.Code)
	assert.Empty(t, h.authnSeen, "oversized request is rejected before authentication")
	assert.Empty(t, h.calls)
}

func (h *harness) do(method, target, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, target, strings.NewReader(body))
	if body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	rec := httptest.NewRecorder()
	h.handler.ServeHTTP(rec, req)
	return rec
}

func envelope(t *testing.T, rec *httptest.ResponseRecorder) httperr.Body {
	t.Helper()
	require.Equal(t, "application/json", rec.Header().Get("Content-Type"), rec.Body.String())
	var env httperr.Response
	dec := json.NewDecoder(rec.Body)
	dec.DisallowUnknownFields()
	require.NoError(t, dec.Decode(&env))
	require.True(t, env.Error.Code.Valid())
	return env.Error
}

func TestFlagGate_disabledModuleIs404BeforeAnythingElse(t *testing.T) {
	tests := []struct {
		name, method, target, body string
	}{
		{name: "valid request", method: http.MethodPost, target: "/v1/auth/login", body: validLogin},
		{name: "malformed JSON body", method: http.MethodPost, target: "/v1/auth/login", body: "{not json"},
		{name: "schema-invalid body", method: http.MethodPost, target: "/v1/auth/login", body: `{"email":1}`},
		{name: "malformed path parameter", method: http.MethodGet, target: "/v1/taxpayers/not-a-uuid/incomes?period=2026-09"},
		{name: "missing required query", method: http.MethodGet, target: "/v1/taxpayers/" + validTaxpayer + "/incomes"},
		{name: "secured operation without credentials", method: http.MethodGet, target: incomesURL},
		{name: "other method on a gated path", method: http.MethodPut, target: "/v1/auth/login"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			h := newHarness(t, setup{flags: flagSet{}, denyAuthn: true})

			rec := h.do(tt.method, tt.target, tt.body)

			assert.Equal(t, http.StatusNotFound, rec.Code)
			assert.Equal(t, apperr.CodeNotFound, envelope(t, rec).Code)
			assert.Empty(t, h.calls, "the handler never runs")
			assert.Empty(t, h.authnSeen, "authentication never runs for a disabled module")
		})
	}
}

func TestNotFound_isIndistinguishableFromADisabledModule(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{}})
	disabled := h.do(http.MethodGet, incomesURL, "")
	missing := h.do(http.MethodGet, "/v1/nope", "")
	wrongMethodOnPlatform := h.do(http.MethodDelete, "/healthz", "")

	for _, rec := range []*httptest.ResponseRecorder{disabled, missing, wrongMethodOnPlatform} {
		assert.Equal(t, http.StatusNotFound, rec.Code)
		assert.Empty(t, rec.Header().Get("Allow"), "no Allow header reveals sibling methods")
		body := envelope(t, rec)
		assert.Equal(t, apperr.CodeNotFound, body.Code)
		assert.Equal(t, "Not found.", body.Message)
	}
}

func TestPlatformOperationsAreNeverGated(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{}, denyAuthn: true})

	rec := h.do(http.MethodGet, "/healthz", "")

	assert.Equal(t, http.StatusOK, rec.Code)
	assert.Equal(t, []string{"getHealth"}, h.calls)
	assert.Empty(t, h.authnSeen, "getHealth declares security: [] so authentication is skipped")
}

func TestAuthn_runsForSecuredOperationsBeforeValidation(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{"module_incomes": true}, denyAuthn: true})

	rec := h.do(http.MethodGet, "/v1/taxpayers/not-a-uuid/incomes", "")

	assert.Equal(t, http.StatusUnauthorized, rec.Code, "an anonymous caller learns nothing about the input schema")
	assert.Equal(t, []string{"/v1/taxpayers/not-a-uuid/incomes"}, h.authnSeen)
	assert.Empty(t, h.calls)
}

func TestAuthn_isSkippedForPublicOperations(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{"module_auth": true}, denyAuthn: true})

	rec := h.do(http.MethodPost, "/v1/auth/login", validLogin)

	assert.Equal(t, http.StatusUnauthorized, rec.Code, "the fake login answers 401 itself")
	assert.Equal(t, []string{"login"}, h.calls)
	assert.Empty(t, h.authnSeen)
}

func TestValidation_rejectsInputThatBreaksTheContract(t *testing.T) {
	tests := []struct {
		name, method, target, body string
		flags                      flagSet
		wantFields                 []string
		wantCodes                  []string
	}{
		{name: "path parameter not a uuid", method: http.MethodGet, target: "/v1/taxpayers/not-a-uuid/incomes?period=2026-09",
			flags: flagSet{"module_incomes": true}, wantFields: []string{"taxpayerId"}, wantCodes: []string{"format"}},
		{name: "required query missing", method: http.MethodGet, target: "/v1/taxpayers/" + validTaxpayer + "/incomes",
			flags: flagSet{"module_incomes": true}, wantFields: []string{"period"}, wantCodes: []string{"required"}},
		{name: "query does not match its pattern", method: http.MethodGet, target: "/v1/taxpayers/" + validTaxpayer + "/incomes?period=2026-13",
			flags: flagSet{"module_incomes": true}, wantFields: []string{"period"}, wantCodes: []string{"pattern"}},
		// The contract's query parameters are closed (MODULE-dashboard §5,
		// MODULE-tax-engine §5): an undeclared one is refused, never ignored.
		{name: "query parameter the operation does not declare", method: http.MethodGet,
			target: "/v1/taxpayers/" + validTaxpayer + "/incomes?period=2026-09&fiscal_year=2026",
			flags:  flagSet{"module_incomes": true}, wantFields: []string{"fiscal_year"}, wantCodes: []string{"additionalProperties"}},
		{name: "required body property missing", method: http.MethodPost, target: "/v1/auth/login", body: `{"email":"ana@example.mx"}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"password"}, wantCodes: []string{"required"}},
		{name: "body property of the wrong type", method: http.MethodPost, target: "/v1/auth/login", body: `{"email":"ana@example.mx","password":7}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"password"}, wantCodes: []string{"type"}},
		{name: "body property too short", method: http.MethodPost, target: "/v1/auth/login", body: `{"email":"ana@example.mx","password":""}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"password"}, wantCodes: []string{"minLength"}},
		{name: "body format checked by the generated decoder", method: http.MethodPost, target: "/v1/auth/login", body: `{"email":"not-an-email","password":"x"}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"body"}, wantCodes: []string{"format"}},
		{name: "malformed JSON", method: http.MethodPost, target: "/v1/auth/login", body: "{not json",
			flags: flagSet{"module_auth": true}, wantFields: []string{"body"}, wantCodes: []string{"invalid"}},
		{name: "required body missing", method: http.MethodPost, target: "/v1/auth/login",
			flags: flagSet{"module_auth": true}, wantFields: []string{"body"}, wantCodes: []string{"required"}},
		// RegisterRequest reaches DocumentAcceptance and LegalDocumentKind through
		// $ref; the field must still be named, never collapsed into body/invalid.
		{name: "$ref body: required property missing", method: http.MethodPost, target: "/v1/auth/register",
			body:  `{"accepted_documents":[` + termsAccepted + `,` + privacyAccepted + `]}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"email"}, wantCodes: []string{"required"}},
		// D8: the password is set at verifyEmail; register refuses one outright.
		{name: "$ref body: register refuses a password (D8)", method: http.MethodPost, target: "/v1/auth/register",
			body:  `{"email":"ana@example.mx","password":"` + validNewPassword + `","accepted_documents":[` + termsAccepted + `,` + privacyAccepted + `]}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"password"}, wantCodes: []string{"additionalProperties"}},
		{name: "$ref body: verifyEmail requires the password (D8)", method: http.MethodPost, target: "/v1/auth/verify-email",
			body:  `{"email":"ana@example.mx","code":"123456"}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"password"}, wantCodes: []string{"required"}},
		{name: "$ref body: property too short", method: http.MethodPost, target: "/v1/auth/verify-email",
			body:  `{"email":"ana@example.mx","code":"123456","password":"short"}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"password"}, wantCodes: []string{"minLength"}},
		{name: "$ref body: array too short", method: http.MethodPost, target: "/v1/auth/register",
			body:  `{"email":"ana@example.mx","accepted_documents":[` + termsAccepted + `]}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"accepted_documents"}, wantCodes: []string{"minItems"}},
		{name: "$ref body: enum inside a referenced item", method: http.MethodPost, target: "/v1/auth/register",
			body:  `{"email":"ana@example.mx","accepted_documents":[` + termsAccepted + `,{"kind":"nope","version":"1"}]}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"accepted_documents.1.kind"}, wantCodes: []string{"enum"}},
		{name: "$ref body: property of the wrong type", method: http.MethodPost, target: "/v1/auth/verify-email",
			body:  `{"email":"ana@example.mx","code":"123456","password":7}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"password"}, wantCodes: []string{"type"}},
		{name: "$ref body: unknown property", method: http.MethodPost, target: "/v1/auth/register",
			body:  `{"email":"ana@example.mx","accepted_documents":[` + termsAccepted + `,` + privacyAccepted + `],"role":"admin"}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"role"}, wantCodes: []string{"additionalProperties"}},
		{name: "$ref body: several errors keep their own fields", method: http.MethodPost, target: "/v1/auth/register",
			body:  `{"accepted_documents":[` + termsAccepted + `]}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"accepted_documents", "email"}, wantCodes: []string{"minItems", "required"}},
		{name: "deleteMe without password is a 400 on the field", method: http.MethodDelete, target: "/v1/me", body: `{}`,
			flags: flagSet{"module_auth": true}, wantFields: []string{"password"}, wantCodes: []string{"required"}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			h := newHarness(t, setup{flags: tt.flags})

			rec := h.do(tt.method, tt.target, tt.body)

			require.Equal(t, http.StatusBadRequest, rec.Code, rec.Body.String())
			body := envelope(t, rec)
			assert.Equal(t, apperr.CodeValidationFailed, body.Code)
			var fields, codes []string
			for _, d := range body.Details {
				fields = append(fields, d.Field)
				codes = append(codes, d.Code)
				assert.NotEmpty(t, d.Message)
			}
			assert.Equal(t, tt.wantFields, fields)
			assert.Equal(t, tt.wantCodes, codes)
			assert.Empty(t, h.calls, "the handler never sees invalid input")
		})
	}
}

func TestValidation_neverEchoesTheRejectedValue(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{"module_auth": true}})

	rec := h.do(http.MethodPost, "/v1/auth/login", `{"email":"AAAA010101AAA-not-an-email","password":"x"}`)

	require.Equal(t, http.StatusBadRequest, rec.Code)
	assert.NotContains(t, rec.Body.String(), "AAAA010101AAA")
}

func TestValidation_rejectsOversizedBodies(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{"module_auth": true}, maxBody: 16})

	rec := h.do(http.MethodPost, "/v1/auth/login", validLogin)

	assert.Equal(t, http.StatusRequestEntityTooLarge, rec.Code)
	body := envelope(t, rec)
	assert.Equal(t, apperr.CodePayloadTooLarge, body.Code)
	assert.Empty(t, body.Details)
	assert.Empty(t, h.calls)
}

// M6-08 G-1: the details list is capped, so a request with thousands of
// undeclared query parameters or unknown body properties cannot turn into a
// response many times its size (an unauthenticated amplifier on the public
// operations). The first errors are kept, in order.
func TestValidation_capsTheDetailsList(t *testing.T) {
	const many = 2000
	params := make([]string, 0, many)
	props := make([]string, 0, many)
	for i := range many {
		params = append(params, fmt.Sprintf("q%04d=", i))
		props = append(props, fmt.Sprintf(`"p%04d":1`, i))
	}
	tests := []struct {
		name, method, target, body string
		flags                      flagSet
		wantFirst                  string
	}{
		{name: "undeclared query parameters", method: http.MethodGet,
			target: "/v1/taxpayers/" + validTaxpayer + "/incomes?period=2026-09&" + strings.Join(params, "&"),
			flags:  flagSet{"module_incomes": true}, wantFirst: "q0000"},
		{name: "unknown body properties on a public operation", method: http.MethodPost, target: "/v1/auth/register",
			body:  `{"email":"ana@example.mx","accepted_documents":[` + termsAccepted + `,` + privacyAccepted + `],` + strings.Join(props, ",") + `}`,
			flags: flagSet{"module_auth": true}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			h := newHarness(t, setup{flags: tt.flags})

			rec := h.do(tt.method, tt.target, tt.body)

			require.Equal(t, http.StatusBadRequest, rec.Code)
			body := envelope(t, rec)
			assert.Equal(t, apperr.CodeValidationFailed, body.Code)
			require.Len(t, body.Details, router.MaxFieldErrors)
			if tt.wantFirst != "" {
				assert.Equal(t, tt.wantFirst, body.Details[0].Field)
			}
			assert.Empty(t, h.calls)
		})
	}
}

func TestValidation_handlerStillReadsTheBody(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{"module_auth": true}})

	h.do(http.MethodPost, "/v1/auth/login", validLogin)

	require.Equal(t, []string{"login"}, h.calls)
	assert.Equal(t, "ana@example.mx", string(h.loginBody.Email))
	assert.Equal(t, "x", h.loginBody.Password)
}

func TestHandlerErrors_useTheEnvelope(t *testing.T) {
	tests := []struct {
		name       string
		err        error
		wantStatus int
		wantCode   apperr.Code
	}{
		{name: "typed application error", err: apperr.New(apperr.CodeNotFound, "Not found."),
			wantStatus: http.StatusNotFound, wantCode: apperr.CodeNotFound},
		{name: "unexpected error is a generic 500", err: assert.AnError,
			wantStatus: http.StatusInternalServerError, wantCode: apperr.CodeInternalError},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			h := newHarness(t, setup{flags: flagSet{"module_incomes": true}, incomeErr: tt.err})

			rec := h.do(http.MethodGet, incomesURL, "")

			assert.Equal(t, tt.wantStatus, rec.Code)
			body := envelope(t, rec)
			assert.Equal(t, tt.wantCode, body.Code)
			assert.NotContains(t, rec.Body.String(), assert.AnError.Error())
		})
	}
}

func TestHandlerErrors_internalCausesAreLogged(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{"module_incomes": true}, incomeErr: assert.AnError})

	h.do(http.MethodGet, incomesURL, "")

	assert.Contains(t, h.logs.String(), assert.AnError.Error())
}

func TestNew_failsClosedWhenARouteHasNoOperation(t *testing.T) {
	spec, err := gen.GetSpec()
	require.NoError(t, err)
	pruned := *spec
	pruned.Paths = openapi3.NewPaths()
	for path, item := range spec.Paths.Map() {
		if path != "/healthz" {
			pruned.Paths.Set(path, item)
		}
	}

	_, err = router.New(fakeAPI{}, &pruned, router.Options{Flags: flagSet{}, Authenticators: routertest.Authenticators(recordingAuthn{paths: new([]string)}), Logger: logging.New(&bytes.Buffer{}, nil)})

	assert.ErrorContains(t, err, "GET /healthz")
}

// P0-29 FU2: an operation whose module is ON but whose handler is not built
// yet answers exactly like a hidden module, before authentication, validation
// or the handler: never a panic, a 500 or a 400 that reveals its schema.
func TestNotBuilt_answersLikeAHiddenModuleWithTheFlagOn(t *testing.T) {
	tests := []struct {
		name, method, target, body string
	}{
		{name: "valid request", method: http.MethodPost, target: "/v1/auth/login", body: validLogin},
		{name: "schema-invalid body", method: http.MethodPost, target: "/v1/auth/login", body: `{"email":1}`},
		{name: "secured operation", method: http.MethodGet, target: incomesURL},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			h := newHarness(t, setup{
				flags:     flagSet{"module_auth": true, "module_incomes": true},
				denyAuthn: true,
				notBuilt:  []string{"login", "listIncomes"},
			})

			rec := h.do(tt.method, tt.target, tt.body)

			assert.Equal(t, http.StatusNotFound, rec.Code)
			body := envelope(t, rec)
			assert.Equal(t, apperr.CodeNotFound, body.Code)
			assert.Equal(t, "Not found.", body.Message)
			assert.Empty(t, h.calls, "the handler never runs")
			assert.Empty(t, h.authnSeen, "authentication never runs")
		})
	}
}

func TestNotBuilt_leavesTheOtherOperationsAlone(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{"module_auth": true}, notBuilt: []string{"listIncomes"}})

	rec := h.do(http.MethodPost, "/v1/auth/login", validLogin)

	assert.Equal(t, http.StatusUnauthorized, rec.Code, "the fake login answers 401 itself")
	assert.Equal(t, []string{"login"}, h.calls)
}

func TestNew_failsOnANotBuiltOperationTheContractLacks(t *testing.T) {
	spec, err := gen.GetSpec()
	require.NoError(t, err)

	_, err = router.New(fakeAPI{}, spec, router.Options{
		Flags: flagSet{}, Authenticators: routertest.Authenticators(recordingAuthn{paths: new([]string)}), Logger: logging.New(&bytes.Buffer{}, nil),
		NotBuilt: []string{"logout", "noSuchOperation"},
	})

	assert.ErrorContains(t, err, "noSuchOperation")
}

func TestDefaults(t *testing.T) {
	assert.False(t, router.AllModulesOff{}.Enabled(context.Background(), "module_auth"), "flags default OFF")
}

// There is no pass-through authenticator (M1-07): without one, New fails
// instead of serving secured operations unauthenticated.
func TestNew_requiresAnAuthenticator(t *testing.T) {
	spec, err := gen.GetSpec()
	require.NoError(t, err)

	_, err = router.New(fakeAPI{}, spec, router.Options{Flags: flagSet{}, Logger: logging.New(&bytes.Buffer{}, nil)})

	assert.ErrorContains(t, err, "authenticator")
}

// A bodyless operation (syncSubscription: "any body answers 400") refuses a request
// that carries one, before the handler; an empty body passes.
func TestBodylessOperationsRefuseABody(t *testing.T) {
	h := newHarness(t, setup{flags: flagSet{"module_subscriptions": true}, bodyless: []string{"syncSubscription"}})
	sync := func(body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPost, "/v1/subscription/sync", strings.NewReader(body))
		req.Header.Set("Idempotency-Key", "k-1")
		if body != "" {
			req.Header.Set("Content-Type", "application/json")
		}
		rec := httptest.NewRecorder()
		h.handler.ServeHTTP(rec, req)
		return rec
	}

	for _, body := range []string{"{}", `{"user_id":"x"}`, " "} {
		rec := sync(body)
		require.Equal(t, http.StatusBadRequest, rec.Code, body)
		assert.Equal(t, apperr.CodeValidationFailed, envelope(t, rec).Code, body)
	}
	assert.Empty(t, h.calls, "the handler never sees a body")

	rec := sync("")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, []string{"syncSubscription"}, h.calls)
}

func TestBodylessOperationsMustBeKnownAndBodyless(t *testing.T) {
	spec, err := gen.GetSpec()
	require.NoError(t, err)
	for _, ops := range [][]string{{"noSuchOperation"}, {"login"}} {
		_, err := router.New(fakeAPI{}, spec, router.Options{
			Authenticators:     routertest.Authenticators(recordingAuthn{paths: &[]string{}}),
			BodylessOperations: ops,
		})
		require.Error(t, err, ops)
	}
}
