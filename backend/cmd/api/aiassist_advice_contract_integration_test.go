//go:build integration

package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

func TestContract_getDeductibilityAdviceRulesAndAI(t *testing.T) {
	contract := contracttest.Load(t)
	classifier := &adviceClassificationReader{result: usecase.Classification{CategoryCode: "servicios_profesionales", Confidence: .9}}
	env := newContractEnv(t, pingOK{}, withAIReader(classifier))
	env.apply(t, []string{"module_auth", "module_taxpayers", "module_incomes", "module_expenses", "module_aiassist"}, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_incomes": true, "module_expenses": true, "module_aiassist": true,
	})
	user := env.signUp(t, "advice.contract@example.mx", acceptableSample)
	created := contract.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers",
		createJSON("", "fisica", "GOMA800101AB6", "Contribuyente", `{"regime_code":"612","start_period":"2026-01"}`), user.Tokens.AccessToken))
	require.Equal(t, http.StatusCreated, created.Code, created.Body.String())
	var taxpayer gen.Taxpayer
	require.NoError(t, json.Unmarshal(created.Body.Bytes(), &taxpayer))
	path := "/v1/taxpayers/" + taxpayer.Id.String() + "/deductibility-advice"
	unauthorized := env.send(http.MethodPost, path, `{}`, "")
	unauthorized.Header.Set("Idempotency-Key", "unauthorized")
	unauthorizedRec := contract.ServeOp(t, contracttest.Op("getDeductibilityAdvice"), env.handler, unauthorized)
	require.Equal(t, http.StatusUnauthorized, unauthorizedRec.Code)
	request := func(category, key string) *http.Request {
		body := `{"regime_code":"612","description":"Asesoría contable","amount_cents":125000,"payment_method":"transfer","has_cfdi":true,"paid_on":"2026-09-12"}`
		if category != "" {
			body = `{"regime_code":"612","category_code":"` + category + `","description":"Asesoría contable","amount_cents":125000,"payment_method":"transfer","has_cfdi":true,"paid_on":"2026-09-12"}`
		}
		req := env.send(http.MethodPost, path, body, user.Tokens.AccessToken)
		req.Header.Set("Idempotency-Key", key)
		return req
	}
	serve := func(category, key string) *httptest.ResponseRecorder {
		t.Helper()
		return contract.ServeOp(t, contracttest.Op("getDeductibilityAdvice"), env.handler, request(category, key))
	}

	env.apply(t, []string{"module_aiassist"}, flagtest.Static{"module_aiassist": false})
	flagtest.AssertHidden(t, contract.Serve(t, env.handler, request("servicios_profesionales", "flag-off")))
	env.apply(t, []string{"module_aiassist"}, flagtest.Static{"module_aiassist": true})

	// A regime the taxpayer does not hold is a 422 before any AI call.
	notHeld := env.send(http.MethodPost, path, `{"regime_code":"626","description":"Asesoría contable","amount_cents":125000,"payment_method":"transfer","has_cfdi":true,"paid_on":"2026-09-12"}`, user.Tokens.AccessToken)
	notHeld.Header.Set("Idempotency-Key", "not-held")
	require.Equal(t, http.StatusUnprocessableEntity, contract.ServeOp(t, contracttest.Op("getDeductibilityAdvice"), env.handler, notHeld).Code)
	require.Zero(t, classifier.calls)

	// A selected category takes the free path without consent or provider use.
	rules := serve("servicios_profesionales", "rules-key")
	require.Equal(t, http.StatusOK, rules.Code, rules.Body.String())
	var rulesBody gen.DeductibilityAdvice
	require.NoError(t, json.Unmarshal(rules.Body.Bytes(), &rulesBody))
	require.Equal(t, gen.Rules, rulesBody.Source)
	require.Equal(t, 0, rulesBody.Quota.Used)
	require.Zero(t, classifier.calls)

	// AI classification requires consent, and a successful category uses quota.
	require.Equal(t, http.StatusForbidden, serve("", "no-consent").Code)
	consent := contract.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
		env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, user.Tokens.AccessToken))
	require.Equal(t, http.StatusNoContent, consent.Code)
	ai := serve("", "ai-key")
	require.Equal(t, http.StatusOK, ai.Code, ai.Body.String())
	var aiBody gen.DeductibilityAdvice
	require.NoError(t, json.Unmarshal(ai.Body.Bytes(), &aiBody))
	require.Equal(t, gen.RulesAi, aiBody.Source)
	require.Equal(t, "servicios_profesionales", *aiBody.SuggestedCategoryCode)
	require.Equal(t, 1, aiBody.Quota.Used)
	require.Equal(t, "claude-haiku-5-5", classifier.models[0])
	require.Equal(t, http.StatusConflict, serve("", "ai-key").Code)

	// An empty classification is billed but does not consume a success slot.
	classifier.result = usecase.Classification{CategoryCode: "", Confidence: .1}
	uncertain := serve("", "uncertain-key")
	require.Equal(t, http.StatusOK, uncertain.Code, uncertain.Body.String())
	var uncertainBody gen.DeductibilityAdvice
	require.NoError(t, json.Unmarshal(uncertain.Body.Bytes(), &uncertainBody))
	require.Equal(t, gen.Incierto, uncertainBody.Verdict)
	require.Nil(t, uncertainBody.SuggestedCategoryCode)
	require.Equal(t, 1, uncertainBody.Quota.Used)
}

func TestContract_getDeductibilityAdviceLegalGroundingUsesStoredActivityAndActiveDBCitations(t *testing.T) {
	contract := contracttest.Load(t)
	reader := &adviceGroundedReader{category: usecase.Classification{CategoryCode: "servicios_profesionales", Confidence: .9}, grounded: usecase.GroundedClassification{
		CategoryCode: "servicios_profesionales", Confidence: .9, ActivityLink: domain.ActivityRelated, PassageIDs: []string{"LISR:27:I"},
	}}
	env := newContractEnv(t, pingOK{}, withAIReader(reader))
	env.apply(t, []string{"module_auth", "module_taxpayers", "module_activity", "module_incomes", "module_expenses", "module_aiassist", "module_legalgrounding"}, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_activity": true, "module_incomes": true, "module_expenses": true, "module_aiassist": true, "module_legalgrounding": true,
	})
	seedContractActivity(t, env)
	seedAdviceCorpus(t, env)
	user := env.signUp(t, "advice.grounded@example.mx", acceptableSample)
	created := contract.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers",
		createJSON("", "fisica", "GOMA800101AB6", "Contribuyente", `{"regime_code":"612","start_period":"2026-01"}`), user.Tokens.AccessToken))
	require.Equal(t, http.StatusCreated, created.Code, created.Body.String())
	var taxpayer gen.Taxpayer
	require.NoError(t, json.Unmarshal(created.Body.Bytes(), &taxpayer))
	activityUpdate := contract.ServeOp(t, contracttest.Op("updateTaxpayer"), env.handler, env.send(http.MethodPatch,
		"/v1/taxpayers/"+taxpayer.Id.String(), `{"economic_activity":{"code":"999001","label":"Sensitive stored activity label 771"}}`, user.Tokens.AccessToken))
	require.Equal(t, http.StatusOK, activityUpdate.Code, activityUpdate.Body.String())
	consent := contract.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
		env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, user.Tokens.AccessToken))
	require.Equal(t, http.StatusNoContent, consent.Code)
	path := "/v1/taxpayers/" + taxpayer.Id.String() + "/deductibility-advice"
	request := func(key string) *http.Request {
		req := env.send(http.MethodPost, path, `{"regime_code":"612","description":"Sensitive private expense 772 asesoría contable","amount_cents":125000,"payment_method":"transfer","has_cfdi":true,"paid_on":"2026-09-12"}`, user.Tokens.AccessToken)
		req.Header.Set("Idempotency-Key", key)
		return req
	}
	grounded := contract.ServeOp(t, contracttest.Op("getDeductibilityAdvice"), env.handler, request("grounded-on"))
	require.Equal(t, http.StatusOK, grounded.Code, grounded.Body.String())
	var body gen.DeductibilityAdvice
	require.NoError(t, json.Unmarshal(grounded.Body.Bytes(), &body))
	require.NotNil(t, body.Citations)
	require.Len(t, *body.Citations, 1)
	require.Equal(t, "LISR:27:I", (*body.Citations)[0].Id)
	require.Equal(t, "Texto legal oficial 773: asesoría contable estrictamente indispensable.", (*body.Citations)[0].Excerpt)
	require.Equal(t, "2026.1", *body.CorpusVersion)
	require.Equal(t, "Sensitive stored activity label 771", reader.activity)
	require.NotContains(t, env.logs.String(), "Sensitive stored activity label 771")
	require.NotContains(t, env.logs.String(), "Sensitive private expense 772")
	require.NotContains(t, env.logs.String(), "Texto legal oficial 773")

	rulesRequest := env.send(http.MethodPost, path, `{"regime_code":"612","category_code":"servicios_profesionales","description":"Asesoría contable","amount_cents":125000,"payment_method":"transfer","has_cfdi":true,"paid_on":"2026-09-12"}`, user.Tokens.AccessToken)
	rulesRequest.Header.Set("Idempotency-Key", "grounded-rules-only")
	rulesResponse := contract.ServeOp(t, contracttest.Op("getDeductibilityAdvice"), env.handler, rulesRequest)
	require.Equal(t, http.StatusOK, rulesResponse.Code, rulesResponse.Body.String())
	var rulesBody gen.DeductibilityAdvice
	require.NoError(t, json.Unmarshal(rulesResponse.Body.Bytes(), &rulesBody))
	require.Equal(t, "rules", string(rulesBody.Source))
	require.Len(t, *rulesBody.Citations, 1)
	require.Equal(t, "LISR:27:I", (*rulesBody.Citations)[0].Id)
	require.Equal(t, 1, reader.groundedCall, "rules-only request must not call the model")

	// The same AI endpoint with only module_legalgrounding OFF follows the pre-LG classifier path.
	env.apply(t, []string{"module_legalgrounding"}, flagtest.Static{"module_legalgrounding": false})
	legacy := contract.ServeOp(t, contracttest.Op("getDeductibilityAdvice"), env.handler, request("grounded-off"))
	require.Equal(t, http.StatusOK, legacy.Code, legacy.Body.String())
	var legacyBody gen.DeductibilityAdvice
	require.NoError(t, json.Unmarshal(legacy.Body.Bytes(), &legacyBody))
	require.Empty(t, legacyBody.Citations)
	require.Nil(t, legacyBody.CorpusVersion)
	require.Equal(t, 1, reader.legacyCalls)
}

func seedAdviceCorpus(t *testing.T, env contractEnv) {
	t.Helper()
	var versionID, documentID string
	require.NoError(t, env.owner.QueryRowContext(t.Context(), `INSERT INTO corpus_versions(fiscal_year,version) VALUES (2026,'2026.1') RETURNING id`).Scan(&versionID))
	require.NoError(t, env.owner.QueryRowContext(t.Context(), `INSERT INTO corpus_documents(corpus_version_id,code,publisher,dof_date,effective_from,official_url,source_sha256,retrieved_at)
		VALUES ($1,'LISR','DOF','2026-01-01','2026-01-01','https://www.diputados.gob.mx/LISR',repeat('a',64),now()) RETURNING id`, versionID).Scan(&documentID))
	text := "Texto legal oficial 773: asesoría contable estrictamente indispensable."
	_, err := env.owner.ExecContext(t.Context(), `INSERT INTO corpus_passages(document_id,passage_key,reference,ordinal,text,normalized_text,content_sha256)
		VALUES ($1,'LISR:27:I','Artículo 27, fracción I',1,$2,'texto legal oficial 773 asesoria contable estrictamente indispensable',encode(sha256(convert_to($2,'UTF8')),'hex'))`, documentID, text)
	require.NoError(t, err)
	_, err = env.owner.ExecContext(t.Context(), `INSERT INTO rule_legal_refs(corpus_version_id,regime_code,person_type,category_code,passage_key,confidence)
		VALUES ($1,'612','fisica','servicios_profesionales','LISR:27:I','reviewed')`, versionID)
	require.NoError(t, err)
	_, err = env.owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='approved',approved_at=now(),approved_by='integration-cpa',content_digest=repeat('b',64) WHERE id=$1`, versionID)
	require.NoError(t, err)
	_, err = env.owner.ExecContext(t.Context(), `UPDATE corpus_versions SET status='active' WHERE id=$1`, versionID)
	require.NoError(t, err)
}

// An invalid body answers 400 and a provider outage answers the contract's 503. It runs on its own user so the
// per-minute AI bucket of the main flow above is not spent.
func TestContract_getDeductibilityAdviceProviderUnavailable(t *testing.T) {
	contract := contracttest.Load(t)
	classifier := &adviceClassificationReader{err: domain.ErrUnavailable}
	env := newContractEnv(t, pingOK{}, withAIReader(classifier))
	env.apply(t, []string{"module_auth", "module_taxpayers", "module_incomes", "module_expenses", "module_aiassist"}, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_incomes": true, "module_expenses": true, "module_aiassist": true,
	})
	user := env.signUp(t, "advice.unavailable@example.mx", acceptableSample)
	created := contract.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers",
		createJSON("", "fisica", "GOMA800101AB6", "Contribuyente", `{"regime_code":"612","start_period":"2026-01"}`), user.Tokens.AccessToken))
	require.Equal(t, http.StatusCreated, created.Code, created.Body.String())
	var taxpayer gen.Taxpayer
	require.NoError(t, json.Unmarshal(created.Body.Bytes(), &taxpayer))
	consent := contract.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
		env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, user.Tokens.AccessToken))
	require.Equal(t, http.StatusNoContent, consent.Code)
	path := "/v1/taxpayers/" + taxpayer.Id.String() + "/deductibility-advice"
	invalid := env.send(http.MethodPost, path, `{}`, user.Tokens.AccessToken)
	invalid.Header.Set("Idempotency-Key", "invalid")
	invalidRec := contract.ServeOp(t, contracttest.Op("getDeductibilityAdvice"), env.handler, invalid)
	require.Equal(t, http.StatusBadRequest, invalidRec.Code)
	req := env.send(http.MethodPost, path,
		`{"regime_code":"612","description":"Asesoría contable","amount_cents":125000,"payment_method":"transfer","has_cfdi":true,"paid_on":"2026-09-12"}`, user.Tokens.AccessToken)
	req.Header.Set("Idempotency-Key", "provider-failure")
	require.Equal(t, http.StatusServiceUnavailable, contract.ServeOp(t, contracttest.Op("getDeductibilityAdvice"), env.handler, req).Code)
}

func TestContract_aiDailyCostRefusalsMatchOpenAPI(t *testing.T) {
	for _, tc := range []struct {
		name        string
		userSpend   int64 // already spent today by the caller
		othersSpend int64 // already spent today by another user
		wantStatus  int
		wantCode    string
	}{
		// Caps are the smallest the startup validation accepts: user = scan reservation, global = user.
		{name: "user cap is rate limited", userSpend: minAICostCap, wantStatus: http.StatusTooManyRequests, wantCode: "rate_limited"},
		{name: "global cap is provider unavailable", othersSpend: minAICostCap, wantStatus: http.StatusServiceUnavailable, wantCode: "upstream_unavailable"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			contract := contracttest.Load(t)
			classifier := &adviceClassificationReader{result: usecase.Classification{CategoryCode: "servicios_profesionales", Confidence: .9}}
			env := newContractEnv(t, pingOK{}, withAIReader(classifier), withAICostCaps(minAICostCap, minAICostCap))
			env.apply(t, []string{"module_auth", "module_taxpayers", "module_incomes", "module_expenses", "module_aiassist"}, flagtest.Static{
				"module_auth": true, "module_taxpayers": true, "module_incomes": true, "module_expenses": true, "module_aiassist": true,
			})
			user := env.signUp(t, "cost-cap."+strings.ReplaceAll(tc.name, " ", "-")+"@example.mx", acceptableSample)
			created := contract.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers",
				createJSON("", "fisica", "GOMA800101AB6", "Contribuyente", `{"regime_code":"612","start_period":"2026-01"}`), user.Tokens.AccessToken))
			require.Equal(t, http.StatusCreated, created.Code, created.Body.String())
			var taxpayer gen.Taxpayer
			require.NoError(t, json.Unmarshal(created.Body.Bytes(), &taxpayer))
			consent := contract.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
				env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, user.Tokens.AccessToken))
			require.Equal(t, http.StatusNoContent, consent.Code)
			seedAISpend(t, env, user.User.Id.String(), tc.userSpend)
			if tc.othersSpend > 0 {
				other := env.signUp(t, "cost-cap.other."+strings.ReplaceAll(tc.name, " ", "-")+"@example.mx", acceptableSample)
				seedAISpend(t, env, other.User.Id.String(), tc.othersSpend)
			}
			body := `{"regime_code":"612","description":"Asesoría contable","amount_cents":125000,"payment_method":"transfer","has_cfdi":true,"paid_on":"2026-09-12"}`
			req := env.send(http.MethodPost, "/v1/taxpayers/"+taxpayer.Id.String()+"/deductibility-advice", body, user.Tokens.AccessToken)
			req.Header.Set("Idempotency-Key", "daily-cost-cap")
			rec := contract.ServeOp(t, contracttest.Op("getDeductibilityAdvice"), env.handler, req)
			require.Equal(t, tc.wantStatus, rec.Code, rec.Body.String())
			var problem gen.ErrorResponse
			require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &problem))
			require.Equal(t, gen.ErrorCode(tc.wantCode), problem.Error.Code)
			require.Zero(t, classifier.calls, "a refused call never reaches the provider")
			if tc.wantStatus == http.StatusTooManyRequests {
				require.NotEmpty(t, rec.Header().Get("Retry-After"))
			} else {
				require.Contains(t, env.logs.String(), `"event":"ai_global_cost_cap_reached"`)
				require.Contains(t, env.logs.String(), `"severity":"ERROR"`)
			}
		})
	}
}

// minAICostCap is the scan reservation with the default prices, the smallest
// user cap the startup validation accepts.
const minAICostCap int64 = 273_252

// seedAISpend records cost already spent today by userID, as that user, so the
// ai_daily_spend rollup trigger counts it too.
func seedAISpend(t *testing.T, env contractEnv, userID string, cost int64) {
	t.Helper()
	if cost == 0 {
		return
	}
	require.NoError(t, pgtest.AsUser(t.Context(), env.app, userID, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), `INSERT INTO ai_usage (user_id, kind, model, input_tokens, output_tokens, cost_micro_usd, outcome)
VALUES ($1, 'advise', 'claude-haiku-5-5', 1, 1, $2, 'ok')`, userID, cost)
		return err
	}))
}

type adviceClassificationReader struct {
	result usecase.Classification
	err    error
	calls  int
	models []string
}

type adviceGroundedReader struct {
	category     usecase.Classification
	grounded     usecase.GroundedClassification
	activity     string
	legacyCalls  int
	groundedCall int
}

func (r *adviceGroundedReader) Read(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
	return domain.RawDraft{}, domain.Usage{}, domain.ErrNotReadable
}

func (r *adviceGroundedReader) Classify(_ context.Context, _ string, _ []string, model string) (usecase.Classification, domain.Usage, error) {
	r.legacyCalls++
	return r.category, domain.Usage{Model: model, InputTokens: 1}, nil
}

func (r *adviceGroundedReader) ClassifyGrounded(_ context.Context, _, activity string, _ []string, _ []usecase.GroundingPassage, model string) (usecase.GroundedClassification, domain.Usage, error) {
	r.groundedCall++
	r.activity = activity
	return r.grounded, domain.Usage{Model: model, InputTokens: 1}, nil
}

func (r *adviceClassificationReader) Read(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
	return domain.RawDraft{}, domain.Usage{}, domain.ErrNotReadable
}

func (r *adviceClassificationReader) Classify(_ context.Context, _ string, _ []string, model string) (usecase.Classification, domain.Usage, error) {
	r.calls++
	r.models = append(r.models, model)
	return r.result, domain.Usage{Model: model, InputTokens: 1}, r.err
}
