//go:build integration

package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"image"
	"image/png"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
)

type extractionReader struct {
	result domain.RawDraft
	err    error
}

func (r *extractionReader) Read(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
	return r.result, domain.Usage{}, r.err
}

func extractionMultipart(t *testing.T, data []byte, idempotencyKey, token, taxpayerID string) *http.Request {
	t.Helper()
	var body bytes.Buffer
	writer := multipart.NewWriter(&body)
	part, err := writer.CreateFormFile("file", "invoice.png")
	require.NoError(t, err)
	_, err = part.Write(data)
	require.NoError(t, err)
	require.NoError(t, writer.Close())
	req := httptest.NewRequest(http.MethodPost, "/v1/taxpayers/"+taxpayerID+"/document-extractions", &body)
	req.Header.Set("Content-Type", writer.FormDataContentType())
	req.Header.Set("Idempotency-Key", idempotencyKey)
	req.Header.Set("Authorization", "Bearer "+token)
	req.RemoteAddr = contractClientAddr
	return req
}

func TestContract_createDocumentExtraction(t *testing.T) {
	c := contracttest.Load(t)
	reader := &extractionReader{result: domain.RawDraft{
		IssuedOn:         domain.StringField{Value: "2026-09-12", Confidence: 1},
		IssuerRFC:        domain.StringField{Value: "ABC010101AB1", Confidence: 1},
		IssuerName:       domain.StringField{Value: "MARCADOR-SECRETO-XYZ", Confidence: 1},
		ReceiverRFC:      domain.StringField{Value: "GOMA800101AB6", Confidence: 1},
		ReceiverName:     domain.StringField{Value: "Contribuyente", Confidence: 1},
		CFDIUUID:         domain.StringField{Value: "00000000-0000-4000-8000-000000000000", Confidence: 1},
		PaymentMethod:    domain.StringField{Value: "card_credit", Confidence: 1},
		SubtotalCents:    domain.CentsField{Value: 10000, Confidence: 1},
		IVACents:         domain.CentsField{Value: 1600, Confidence: 1},
		ISRWithheldCents: domain.CentsField{Value: 0, Confidence: 1},
		IVAWithheldCents: domain.CentsField{Value: 0, Confidence: 1},
		TotalCents:       domain.CentsField{Value: 11600, Confidence: 1},
	}}
	env := newContractEnv(t, pingOK{}, withAIReader(reader))
	env.apply(t, []string{"module_auth", "module_taxpayers", "module_incomes", "module_expenses", "module_aiassist"}, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_incomes": true, "module_expenses": true, "module_aiassist": true,
	})
	user := env.signUp(t, "extraction.contract@example.mx", acceptableSample)
	create := c.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers",
		createJSON("", "fisica", "GOMA800101AB6", "Contribuyente", regimeJSON("612")), user.Tokens.AccessToken))
	require.Equal(t, http.StatusCreated, create.Code, create.Body.String())
	var taxpayer gen.Taxpayer
	require.NoError(t, json.Unmarshal(create.Body.Bytes(), &taxpayer))
	taxpayerID := taxpayer.Id.String()

	var pngBuffer bytes.Buffer
	require.NoError(t, png.Encode(&pngBuffer, image.NewRGBA(image.Rect(0, 0, 1, 1))))
	png := pngBuffer.Bytes()
	request := func(data []byte, key string) *http.Request {
		return extractionMultipart(t, data, key, user.Tokens.AccessToken, taxpayerID)
	}
	serve := func(data []byte, key string) *httptest.ResponseRecorder {
		t.Helper()
		return c.ServeOp(t, contracttest.Op("createDocumentExtraction"), env.handler, request(data, key))
	}

	// The module is hidden when disabled, with its prerequisites left enabled.
	env.apply(t, []string{"module_aiassist"}, flagtest.Static{"module_aiassist": false})
	flagtest.AssertHidden(t, c.Serve(t, env.handler, request(png, "flag-off")))
	env.apply(t, []string{"module_aiassist"}, flagtest.Static{"module_aiassist": true})

	// Valid XML is deterministic and does not spend AI quota.
	xml := []byte(`<cfdi:Comprobante xmlns:cfdi="http://www.sat.gob.mx/cfd/4" xmlns:tfd="http://www.sat.gob.mx/TimbreFiscalDigital" Version="4.0" Fecha="2026-09-12T12:00:00" SubTotal="100.00" Total="116.00" TipoDeComprobante="I"><cfdi:Emisor Rfc="ABC010101AB1" Nombre="MARCADOR-SECRETO-XYZ"/><cfdi:Receptor Rfc="GOMA800101AB6" Nombre="Contribuyente"/><cfdi:Impuestos><cfdi:Traslados><cfdi:Traslado Impuesto="002" Importe="16.00"/></cfdi:Traslados></cfdi:Impuestos><cfdi:Complemento><tfd:TimbreFiscalDigital UUID="00000000-0000-4000-8000-000000000000"/></cfdi:Complemento></cfdi:Comprobante>`)
	xmlReq := extractionMultipart(t, xml, "xml-key-secret", user.Tokens.AccessToken, taxpayerID)
	xmlRec := c.ServeOp(t, contracttest.Op("createDocumentExtraction"), env.handler, xmlReq)
	assert.Equal(t, http.StatusOK, xmlRec.Code, xmlRec.Body.String())
	assert.Contains(t, xmlRec.Body.String(), `"source":"xml"`)
	assert.Contains(t, xmlRec.Body.String(), `"direction":"expense"`)
	assert.Contains(t, xmlRec.Body.String(), `"used":0`)

	assert.Equal(t, http.StatusForbidden, serve(png, "consent-required").Code)
	consent := c.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
		env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, user.Tokens.AccessToken))
	require.Equal(t, http.StatusNoContent, consent.Code)
	aiRec := serve(png, "ai-key")
	assert.Equal(t, http.StatusOK, aiRec.Code, aiRec.Body.String())
	assert.Contains(t, aiRec.Body.String(), `"source":"ai"`)
	assert.Contains(t, aiRec.Body.String(), `"used":1`)
	assert.Equal(t, http.StatusConflict, serve(png, "ai-key").Code)

	// Provider failure releases the reservation so the same key can retry.
	reader.err = domain.ErrUnavailable
	failedKey := "retry-key"
	assert.Equal(t, http.StatusServiceUnavailable, serve(png, failedKey).Code)
	reader.err = nil
	assert.Equal(t, http.StatusOK, serve(png, failedKey).Code)

	// A second caller with its own taxpayer: the first one has spent its
	// per-minute budget (6) on the requests above.
	second := env.signUp(t, "second-extraction.contract@example.mx", acceptableSample)
	secondCreate := c.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers",
		createJSON("", "fisica", "GOMA800101AB6", "Contribuyente", regimeJSON("612")), second.Tokens.AccessToken))
	require.Equal(t, http.StatusCreated, secondCreate.Code, secondCreate.Body.String())
	var secondTaxpayer gen.Taxpayer
	require.NoError(t, json.Unmarshal(secondCreate.Body.Bytes(), &secondTaxpayer))
	serveSecond := func(data []byte, key string) *httptest.ResponseRecorder {
		t.Helper()
		return c.ServeOp(t, contracttest.Op("createDocumentExtraction"), env.handler,
			extractionMultipart(t, data, key, second.Tokens.AccessToken, secondTaxpayer.Id.String()))
	}
	large := serveSecond(bytes.Repeat([]byte("x"), 5<<20+1), "large")
	assert.Equal(t, http.StatusRequestEntityTooLarge, large.Code)
	assert.Contains(t, large.Body.String(), "payload_too_large")
	garbage := serveSecond([]byte("not a document"), "garbage")
	assert.Equal(t, http.StatusBadRequest, garbage.Code)
	assert.Contains(t, garbage.Body.String(), "unsupported_file")

	// An unreadable document answers 422 and consumes no success quota.
	secondConsent := c.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
		env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, second.Tokens.AccessToken))
	require.Equal(t, http.StatusNoContent, secondConsent.Code)
	reader.err = domain.ErrNotReadable
	unreadable := serveSecond(png, "unreadable")
	reader.err = nil
	assert.Equal(t, http.StatusUnprocessableEntity, unreadable.Code, unreadable.Body.String())
	assert.Contains(t, unreadable.Body.String(), "not_readable")
	quota := c.ServeOp(t, contracttest.Op("getAiQuota"), env.handler,
		env.send(http.MethodGet, "/v1/me/ai-quota", "", second.Tokens.AccessToken))
	require.Equal(t, http.StatusOK, quota.Code, quota.Body.String())
	var secondQuota gen.AiQuota
	require.NoError(t, json.Unmarshal(quota.Body.Bytes(), &secondQuota))
	assert.Equal(t, 0, secondQuota.Scans.Used, "a failed scan consumes no quota")

	// No valid token: 401.
	unauthenticated := c.ServeOp(t, contracttest.Op("createDocumentExtraction"), env.handler,
		extractionMultipart(t, png, "no-token", "not-a-token", taxpayerID))
	assert.Equal(t, http.StatusUnauthorized, unauthenticated.Code)

	// The other caller cannot use this taxpayer.
	other := env.signUp(t, "other-extraction.contract@example.mx", acceptableSample)
	unowned := c.ServeOp(t, contracttest.Op("createDocumentExtraction"), env.handler,
		extractionMultipart(t, png, "unowned", other.Tokens.AccessToken, taxpayerID))
	assert.Equal(t, http.StatusNotFound, unowned.Code)

	require.NotEmpty(t, env.logs.String(), "log capture must be wired, or the checks below pass vacuously")
	for _, marker := range []string{"MARCADOR-SECRETO-XYZ", "ABC010101AB1", "xml-key-secret", "ai-key", failedKey} {
		assert.NotContains(t, env.logs.String(), marker, fmt.Sprintf("logs exposed %q", marker))
	}
}

func TestContract_createDocumentExtractionRateLimit(t *testing.T) {
	c := contracttest.Load(t)
	env := newContractEnv(t, pingOK{})
	env.apply(t, []string{"module_auth", "module_taxpayers", "module_incomes", "module_expenses", "module_aiassist"}, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_incomes": true, "module_expenses": true, "module_aiassist": true,
	})
	user := env.signUp(t, "extraction-rate.contract@example.mx", acceptableSample)
	created := c.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers",
		createJSON("", "fisica", "GOMA800101AB6", "Contribuyente", regimeJSON("612")), user.Tokens.AccessToken))
	require.Equal(t, http.StatusCreated, created.Code, created.Body.String())
	var taxpayer gen.Taxpayer
	require.NoError(t, json.Unmarshal(created.Body.Bytes(), &taxpayer))
	var imageBuffer bytes.Buffer
	require.NoError(t, png.Encode(&imageBuffer, image.NewRGBA(image.Rect(0, 0, 1, 1))))
	var seventh *httptest.ResponseRecorder
	for i := range 7 {
		rec := c.ServeOp(t, contracttest.Op("createDocumentExtraction"), env.handler,
			extractionMultipart(t, imageBuffer.Bytes(), fmt.Sprintf("rate-%d", i), user.Tokens.AccessToken, taxpayer.Id.String()))
		if i == 6 {
			seventh = rec
			continue
		}
		assert.NotEqual(t, http.StatusTooManyRequests, rec.Code, "request %d must be admitted", i+1)
	}
	require.NotNil(t, seventh)
	assert.Equal(t, http.StatusTooManyRequests, seventh.Code, seventh.Body.String())
	assert.Contains(t, seventh.Body.String(), "rate_limited")
	assert.NotEmpty(t, seventh.Header().Get("Retry-After"))
}
