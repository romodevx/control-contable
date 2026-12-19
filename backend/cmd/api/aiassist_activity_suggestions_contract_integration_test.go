//go:build integration

package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"testing"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
)

func TestContract_suggestEconomicActivitiesIsHiddenWhenEitherFlagIsOff(t *testing.T) {
	contract := contracttest.Load(t)
	env := newContractEnv(t, pingOK{})
	path := "/v1/economic-activity-suggestions"
	request := func() *http.Request {
		req := env.send(http.MethodPost, path, `{"description":"Diseño de páginas web"}`, "")
		req.Header.Set("Idempotency-Key", "flag-off")
		return req
	}
	dependencies := []string{"module_taxpayers", "module_aiassist", "module_activity", "module_expenses", "module_incomes"}

	t.Run("module_activity OFF", func(t *testing.T) {
		env.apply(t, dependencies, flagtest.Static{
			"module_taxpayers": true, "module_aiassist": true, "module_activity": false, "module_expenses": true, "module_incomes": true,
		})
		flagtest.AssertHidden(t, contract.ServeOp(t, contracttest.Op("suggestEconomicActivities"), env.handler, request()))
	})

	t.Run("module_aiassist OFF", func(t *testing.T) {
		env.apply(t, dependencies, flagtest.Static{
			"module_taxpayers": true, "module_aiassist": false, "module_activity": true, "module_expenses": true, "module_incomes": true,
		})
		flagtest.AssertHidden(t, contract.ServeOp(t, contracttest.Op("suggestEconomicActivities"), env.handler, request()))
	})
}

func TestContract_suggestEconomicActivitiesReturnsNoMatchWhenCatalogHasNoMatches(t *testing.T) {
	contract := contracttest.Load(t)
	env := newContractEnv(t, pingOK{})
	modules := []string{"module_auth", "module_taxpayers", "module_activity", "module_aiassist", "module_expenses", "module_incomes"}
	env.apply(t, modules, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_activity": true, "module_aiassist": true, "module_expenses": true, "module_incomes": true,
	})
	user := env.signUp(t, "activity.suggestion.contract@example.mx", acceptableSample)
	consent := contract.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
		env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, user.Tokens.AccessToken))
	if consent.Code != http.StatusNoContent {
		t.Fatalf("consent status %d: %s", consent.Code, consent.Body.String())
	}
	req := env.send(http.MethodPost, "/v1/economic-activity-suggestions", `{"description":"A description with no catalog matches"}`, user.Tokens.AccessToken)
	req.Header.Set("Idempotency-Key", "empty-catalog")
	rec := contract.ServeOp(t, contracttest.Op("suggestEconomicActivities"), env.handler, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("suggestion status %d: %s", rec.Code, rec.Body.String())
	}
	var body struct {
		Error struct {
			Code    string `json:"code"`
			Message string `json:"message"`
			Details []struct {
				Field string `json:"field"`
				Code  string `json:"code"`
			} `json:"details"`
		} `json:"error"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if body.Error.Code != "validation_failed" || len(body.Error.Details) != 1 || body.Error.Details[0].Field != "description" || body.Error.Details[0].Code != "no_match" || body.Error.Message == "" {
		t.Fatalf("unexpected no-match error: %+v", body.Error)
	}
}

func TestContract_suggestEconomicActivitiesSharesPerMinuteLimitAcrossClientIPs(t *testing.T) {
	contract := contracttest.Load(t)
	env := newContractEnv(t, pingOK{})
	modules := []string{"module_auth", "module_taxpayers", "module_activity", "module_aiassist", "module_expenses", "module_incomes"}
	env.apply(t, modules, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_activity": true, "module_aiassist": true, "module_expenses": true, "module_incomes": true,
	})
	user := env.signUp(t, "activity.suggestion.ratelimit@example.mx", acceptableSample)
	consent := contract.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
		env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, user.Tokens.AccessToken))
	if consent.Code != http.StatusNoContent {
		t.Fatalf("consent status %d: %s", consent.Code, consent.Body.String())
	}

	for i := 1; i <= 7; i++ {
		req := env.send(http.MethodPost, "/v1/economic-activity-suggestions", `{"description":"Actividad sin coincidencia"}`, user.Tokens.AccessToken)
		req.Header.Set("Idempotency-Key", fmt.Sprintf("different-ip-%d", i))
		req.RemoteAddr = fmt.Sprintf("198.51.100.%d:1234", i)
		rec := contract.ServeOp(t, contracttest.Op("suggestEconomicActivities"), env.handler, req)
		if i < 7 && rec.Code == http.StatusTooManyRequests {
			t.Fatalf("request %d from a new IP was rate limited early: %s", i, rec.Body.String())
		}
		if i == 7 {
			if rec.Code != http.StatusTooManyRequests {
				t.Fatalf("seventh request status %d, want 429: %s", rec.Code, rec.Body.String())
			}
			if rec.Header().Get("Retry-After") == "" {
				t.Fatal("rate limited response has no Retry-After")
			}
		}
	}
}

func TestContract_suggestEconomicActivitiesSharesPerMinuteLimitAcrossUsersAtOneIP(t *testing.T) {
	contract := contracttest.Load(t)
	env := newContractEnv(t, pingOK{})
	modules := []string{"module_auth", "module_taxpayers", "module_activity", "module_aiassist", "module_expenses", "module_incomes"}
	env.apply(t, modules, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_activity": true, "module_aiassist": true, "module_expenses": true, "module_incomes": true,
	})
	users := []string{
		env.signUp(t, "activity.suggestion.iplimit.one@example.mx", acceptableSample).Tokens.AccessToken,
		env.signUp(t, "activity.suggestion.iplimit.two@example.mx", acceptableSample).Tokens.AccessToken,
	}
	for _, token := range users {
		consent := contract.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
			env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, token))
		if consent.Code != http.StatusNoContent {
			t.Fatalf("consent status %d: %s", consent.Code, consent.Body.String())
		}
	}

	// Seven requests exceed the shared IP bucket while each user's four-or-fewer
	// requests stay below the per-user bucket. No catalog match means no AI call.
	for i := 1; i <= 7; i++ {
		token := users[(i-1)%len(users)]
		req := env.send(http.MethodPost, "/v1/economic-activity-suggestions", `{"description":"Actividad sin coincidencia"}`, token)
		req.Header.Set("Idempotency-Key", fmt.Sprintf("shared-ip-%d", i))
		req.RemoteAddr = "198.51.100.77:1234"
		rec := contract.ServeOp(t, contracttest.Op("suggestEconomicActivities"), env.handler, req)
		if i < 7 && rec.Code == http.StatusTooManyRequests {
			t.Fatalf("request %d was rate limited before the shared IP limit: %s", i, rec.Body.String())
		}
		if i == 7 {
			if rec.Code != http.StatusTooManyRequests {
				t.Fatalf("seventh request status %d, want 429: %s", rec.Code, rec.Body.String())
			}
			if rec.Header().Get("Retry-After") == "" {
				t.Fatal("rate limited response has no Retry-After")
			}
		}
	}
}

func TestContract_suggestEconomicActivitiesRequiresVerifiedEmail(t *testing.T) {
	contract := contracttest.Load(t)
	env := newContractEnv(t, pingOK{})
	modules := []string{"module_auth", "module_taxpayers", "module_activity", "module_aiassist", "module_expenses", "module_incomes"}
	env.apply(t, modules, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_activity": true, "module_aiassist": true, "module_expenses": true, "module_incomes": true,
	})
	const email = "activity.suggestion.unverified@example.mx"
	registered := env.do(env.post("/v1/auth/register", registerJSON(email, "v1")))
	if registered.Code != http.StatusAccepted {
		t.Fatalf("registration status %d: %s", registered.Code, registered.Body.String())
	}
	pendingLogin := env.do(env.post("/v1/auth/login", loginJSON(email, acceptableSample)))
	if pendingLogin.Code != http.StatusUnauthorized {
		t.Fatalf("unverified login status %d, want 401: %s", pendingLogin.Code, pendingLogin.Body.String())
	}
	// Pending accounts cannot obtain a bearer token, so the suggestions route
	// rejects the call at authentication before its verified-email precondition.
	req := env.send(http.MethodPost, "/v1/economic-activity-suggestions", `{"description":"Diseño de páginas web"}`, "")
	req.Header.Set("Idempotency-Key", "unverified-user")
	rec := contract.ServeOp(t, contracttest.Op("suggestEconomicActivities"), env.handler, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("unauthenticated suggestions status %d, want 401: %s", rec.Code, rec.Body.String())
	}
}
