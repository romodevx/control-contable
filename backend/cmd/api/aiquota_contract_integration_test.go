//go:build integration

package main

import (
	"encoding/json"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
)

func TestContract_getAiQuotaFlagAndSchema(t *testing.T) {
	c := contracttest.Load(t)
	flagtest.OnOff(t, "module_aiassist", func(t *testing.T, f flagtest.Static, on bool) {
		env := newContractEnv(t, pingOK{})
		// Prerequisites stay ON so only module_aiassist decides the answer.
		flags := flagtest.Static{"module_auth": true, "module_taxpayers": true, "module_incomes": true, "module_expenses": true, "module_aiassist": f["module_aiassist"]}
		env.apply(t, []string{"module_aiassist", "module_expenses", "module_incomes", "module_taxpayers", "module_auth"}, flags)
		if !on {
			rec := c.Serve(t, env.handler, env.send(http.MethodGet, "/v1/me/ai-quota", "", "no-token"))
			flagtest.AssertHidden(t, rec)
			return
		}
		user := env.signUp(t, "quota.contract@example.mx", acceptableSample)
		rec := c.ServeOp(t, contracttest.Op("getAiQuota"), env.handler,
			env.send(http.MethodGet, "/v1/me/ai-quota", "", user.Tokens.AccessToken))
		require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
		var got gen.AiQuota
		require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &got))
		assert.Equal(t, gen.Trial, got.AccessLevel)
		assert.Equal(t, gen.AiQuotaCounter{Used: 0, Limit: 10}, got.Scans)
		assert.Equal(t, gen.AiQuotaCounter{Used: 0, Limit: 10}, got.Advice)
		assert.Nil(t, got.ResetsAt)
		assert.False(t, got.UpgradeRequired)
		assert.Equal(t, gen.AiConsentState{CurrentVersion: "2026-12-v2", Accepted: false}, got.Consent)
	})
}

func TestContract_acceptAiConsentAndQuotaState(t *testing.T) {
	c := contracttest.Load(t)
	flagtest.OnOff(t, "module_aiassist", func(t *testing.T, f flagtest.Static, on bool) {
		env := newContractEnv(t, pingOK{})
		flags := flagtest.Static{"module_auth": true, "module_taxpayers": true, "module_incomes": true, "module_expenses": true, "module_aiassist": f["module_aiassist"]}
		env.apply(t, []string{"module_aiassist", "module_expenses", "module_incomes", "module_taxpayers", "module_auth"}, flags)
		if !on {
			rec := c.Serve(t, env.handler, env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, "no-token"))
			flagtest.AssertHidden(t, rec)
			return
		}
		user := env.signUp(t, "ai-consent.contract@example.mx", acceptableSample)
		stale := c.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
			env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"old-version"}`, user.Tokens.AccessToken))
		assert.Equal(t, http.StatusBadRequest, stale.Code, stale.Body.String())

		for range 2 {
			rec := c.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
				env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, user.Tokens.AccessToken))
			assert.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
		}
		quota := c.ServeOp(t, contracttest.Op("getAiQuota"), env.handler,
			env.send(http.MethodGet, "/v1/me/ai-quota", "", user.Tokens.AccessToken))
		var got gen.AiQuota
		require.NoError(t, json.Unmarshal(quota.Body.Bytes(), &got))
		assert.True(t, got.Consent.Accepted)
	})
}

func TestContract_withdrawAiConsentIsAuthenticatedAndIdempotent(t *testing.T) {
	c := contracttest.Load(t)
	flagtest.OnOff(t, "module_aiassist", func(t *testing.T, f flagtest.Static, on bool) {
		env := newContractEnv(t, pingOK{})
		flags := flagtest.Static{"module_auth": true, "module_taxpayers": true, "module_incomes": true, "module_expenses": true, "module_aiassist": f["module_aiassist"]}
		env.apply(t, []string{"module_aiassist", "module_expenses", "module_incomes", "module_taxpayers", "module_auth"}, flags)
		if !on {
			rec := c.Serve(t, env.handler, env.send(http.MethodDelete, "/v1/me/ai-consent", "", "no-token"))
			flagtest.AssertHidden(t, rec)
			return
		}

		unauthorized := c.ServeOp(t, contracttest.Op("withdrawAiConsent"), env.handler,
			env.send(http.MethodDelete, "/v1/me/ai-consent", "", "no-token"))
		require.Equal(t, http.StatusUnauthorized, unauthorized.Code, unauthorized.Body.String())

		user := env.signUp(t, "ai-consent-withdraw.contract@example.mx", acceptableSample)
		accepted := c.ServeOp(t, contracttest.Op("acceptAiConsent"), env.handler,
			env.send(http.MethodPut, "/v1/me/ai-consent", `{"version":"2026-12-v2"}`, user.Tokens.AccessToken))
		require.Equal(t, http.StatusNoContent, accepted.Code, accepted.Body.String())
		for range 2 {
			withdrawn := c.ServeOp(t, contracttest.Op("withdrawAiConsent"), env.handler,
				env.send(http.MethodDelete, "/v1/me/ai-consent", "", user.Tokens.AccessToken))
			require.Equal(t, http.StatusNoContent, withdrawn.Code, withdrawn.Body.String())
		}
		quota := c.ServeOp(t, contracttest.Op("getAiQuota"), env.handler,
			env.send(http.MethodGet, "/v1/me/ai-quota", "", user.Tokens.AccessToken))
		var got gen.AiQuota
		require.NoError(t, json.Unmarshal(quota.Body.Bytes(), &got))
		assert.False(t, got.Consent.Accepted)

		noConsent := c.ServeOp(t, contracttest.Op("withdrawAiConsent"), env.handler,
			env.send(http.MethodDelete, "/v1/me/ai-consent", "", user.Tokens.AccessToken))
		assert.Equal(t, http.StatusNoContent, noConsent.Code)
	})
}
