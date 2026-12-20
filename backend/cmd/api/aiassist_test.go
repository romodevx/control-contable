package main

import (
	"bytes"
	"context"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	aiassistdomain "github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	aiassistusecase "github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	expensesusecase "github.com/romodevx/control-contable/backend/internal/expenses/usecase"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
	legaldomain "github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
	taxpayersusecase "github.com/romodevx/control-contable/backend/internal/taxpayers/usecase"
)

func TestNewAIQuotaModuleRequiresModelPrices(t *testing.T) {
	for _, tc := range []struct {
		name       string
		extract    string
		escalation string
		userCap    int64
		globalCap  int64
		want       string
	}{
		{name: "unpriced extract", extract: "unpriced", escalation: "claude-sonnet-5-5", userCap: 500_000, globalCap: 20_000_000, want: "unpriced"},
		{name: "unpriced escalation", extract: "claude-haiku-5-5", escalation: "unpriced", userCap: 500_000, globalCap: 20_000_000, want: "unpriced"},
		{name: "user cap below scan reservation", extract: "claude-haiku-5-5", escalation: "claude-sonnet-5-5", userCap: 273_251, globalCap: 20_000_000, want: "AI_USER_DAILY_COST_CAP_MICRO_USD"},
		{name: "global cap below user cap", extract: "claude-haiku-5-5", escalation: "claude-sonnet-5-5", userCap: 500_000, globalCap: 499_999, want: "AI_GLOBAL_DAILY_COST_CAP_MICRO_USD"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			cfg := config.AI{ExtractModel: tc.extract, EscalationModel: tc.escalation, Prices: config.DefaultAIPrices(),
				UserDailyCostCapMicroUSD: tc.userCap, GlobalDailyCostCapMicroUSD: tc.globalCap, PerMinuteCallLimit: 6}
			_, err := newAIQuotaModule(aiQuotaWiring{config: cfg, tx: noopTx{}, clock: clock.NewFixed(time.Date(2026, time.December, 18, 12, 0, 0, 0, time.UTC)), logger: slog.Default()})
			require.ErrorContains(t, err, tc.want)
		})
	}
}

// The Haiku-only rule guards the real provider: it fails closed when Anthropic
// is configured (AI_PROVIDER=anthropic and a key) and is skipped otherwise, so a
// fake or keyless setup never blocks the API's boot (LG epic review, minor 1).
func TestNewAIQuotaModuleHaikuCheckOnlyWithTheRealProvider(t *testing.T) {
	const sonnet = "claude-sonnet-5-5"
	for _, tc := range []struct {
		name      string
		provider  string
		apiKey    string
		extract   string
		wantHaiku bool
	}{
		{name: "anthropic with key, non-Haiku", provider: "anthropic", apiKey: "k", extract: sonnet, wantHaiku: true},
		{name: "anthropic without key, non-Haiku", provider: "anthropic", extract: sonnet},
		{name: "fake with key, non-Haiku", provider: "fake", apiKey: "k", extract: sonnet},
		{name: "fake without key, non-Haiku", provider: "fake", extract: sonnet},
		{name: "anthropic with key, Haiku", provider: "anthropic", apiKey: "k", extract: "claude-haiku-5-5"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			cfg := config.AI{Provider: tc.provider, APIKey: config.NewSecret(tc.apiKey), ExtractModel: tc.extract, EscalationModel: sonnet,
				Prices: config.DefaultAIPrices(), UserDailyCostCapMicroUSD: 2_000_000, GlobalDailyCostCapMicroUSD: 20_000_000, PerMinuteCallLimit: 6}
			// Without the extraction wiring the module stops at its first missing
			// dependency, after the model checks: any error but the Haiku one means
			// the check was skipped.
			_, err := newAIQuotaModule(aiQuotaWiring{config: cfg, tx: noopTx{}, clock: clock.NewFixed(time.Date(2026, time.December, 18, 12, 0, 0, 0, time.UTC)), logger: slog.Default()})
			require.Error(t, err)
			if tc.wantHaiku {
				require.ErrorContains(t, err, "AI_EXTRACT_MODEL must be a Haiku model")
				return
			}
			require.NotContains(t, err.Error(), "Haiku")
			require.ErrorIs(t, err, aiassistusecase.ErrMissingExtractionDependency)
		})
	}
}

func TestAdviceLegalPassageRejectsInvalidPublishedDate(t *testing.T) {
	_, err := adviceLegalPassage(legaldomain.Passage{PublishedOn: "bad"})
	require.ErrorContains(t, err, "parse legal passage published date")
}

func TestNewAIQuotaModuleWithoutAPIKeyBuildsExtractionAndWarnsOnce(t *testing.T) {
	var logs bytes.Buffer
	cfg := config.AI{
		ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5",
		RequestTimeout: 20 * time.Second,
		Prices:         config.DefaultAIPrices(), CircuitFailureThreshold: 5, CircuitCooldown: time.Minute, TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300,
		TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000,
		MaxInflightPerUser: 2, PerMinuteCallLimit: 6,
	}
	module, err := newAIQuotaModule(aiQuotaWiring{
		config: cfg, tx: noopTx{}, clock: clock.NewFixed(time.Date(2026, time.December, 18, 12, 0, 0, 0, time.UTC)), logger: slog.New(slog.NewTextHandler(&logs, nil)),
		limits: &ratelimitpg.Store{}, taxpayers: aiTaxpayerQueriesStub{}, categories: categoryCodeReaderStub{}, rules: adviceRulesStub{},
	})
	require.NoError(t, err)
	require.NotNil(t, module.extractionHandler)
	require.NotNil(t, module.adviceHandler)
	require.Contains(t, module.userLimits, "createDocumentExtraction")
	require.Contains(t, module.userLimits, "getDeductibilityAdvice")
	require.Contains(t, module.userLimits, "suggestEconomicActivities")
	require.Equal(t, 1, bytes.Count(logs.Bytes(), []byte("ANTHROPIC_API_KEY is not configured")))
}

// A missing key is reported at startup at ERROR only where AI is intended (FOLLOW-UPS
// row 189): module_aiassist ON at startup or AI_PROVIDER_REQUIRED=true, in a shared
// environment. Otherwise it is expected (ai_enabled = false) and logged at INFO.
func TestAIMissingKeySeverity(t *testing.T) {
	for _, tc := range []struct {
		name     string
		env      config.Environment
		intended bool
		want     slog.Level
	}{
		{name: "local intended warns", env: config.EnvDev, intended: true, want: slog.LevelWarn},
		{name: "local not intended informs", env: config.EnvDev, want: slog.LevelInfo},
		{name: "staging intended errors", env: config.EnvStaging, intended: true, want: slog.LevelError},
		{name: "production intended errors", env: config.EnvProduction, intended: true, want: slog.LevelError},
		{name: "staging not intended informs", env: config.EnvStaging, want: slog.LevelInfo},
		{name: "production not intended informs", env: config.EnvProduction, want: slog.LevelInfo},
	} {
		t.Run(tc.name, func(t *testing.T) {
			require.Equal(t, tc.want, aiKeyMissingLogLevel(tc.env, tc.intended))
			require.Equal(t, tc.want.String(), aiKeyMissingSeverity(tc.env, tc.intended))
		})
	}
}

// The startup line reads module_aiassist and AI_PROVIDER_REQUIRED to decide its level.
func TestNewAIQuotaModuleMissingKeyLevelFollowsIntent(t *testing.T) {
	for _, tc := range []struct {
		name     string
		flagOn   bool
		required bool
		want     string
	}{
		{name: "flag off, not required", want: "level=INFO"},
		{name: "flag on", flagOn: true, want: "level=ERROR"},
		{name: "required without flag", required: true, want: "level=ERROR"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var logs bytes.Buffer
			cfg := config.AI{
				Required: tc.required, ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5",
				RequestTimeout: 20 * time.Second,
				Prices:         config.DefaultAIPrices(), CircuitFailureThreshold: 5, CircuitCooldown: time.Minute, TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300,
				TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000,
				MaxInflightPerUser: 2, PerMinuteCallLimit: 6,
			}
			_, err := newAIQuotaModule(aiQuotaWiring{
				env: config.EnvProduction, config: cfg, tx: noopTx{}, clock: clock.NewFixed(time.Date(2026, time.December, 18, 12, 0, 0, 0, time.UTC)),
				logger: slog.New(slog.NewTextHandler(&logs, nil)), flags: flagtest.Static{"module_aiassist": tc.flagOn},
				limits: &ratelimitpg.Store{}, taxpayers: aiTaxpayerQueriesStub{}, categories: categoryCodeReaderStub{}, rules: adviceRulesStub{},
			})
			require.NoError(t, err)
			var line string
			for _, l := range strings.Split(logs.String(), "\n") {
				if strings.Contains(l, "event=ai_provider_key_missing") {
					line = l
				}
			}
			require.Contains(t, line, tc.want)
			require.Contains(t, line, "severity="+strings.TrimPrefix(tc.want, "level="))
		})
	}
}

type adviceRulesStub struct{}

func (adviceRulesStub) Context(context.Context, string, string, fiscal.RegimeCode, fiscal.Date) ([]string, error) {
	return []string{"software"}, nil
}

func (adviceRulesStub) Facts(context.Context, aiassistusecase.AdviceFactsInput) (aiassistdomain.AdviceFacts, error) {
	return aiassistdomain.AdviceFacts{}, nil
}

type aiTaxpayerQueriesStub struct{}

func (aiTaxpayerQueriesStub) Profile(context.Context, string, string) (taxpayersusecase.TaxpayerProfile, error) {
	return taxpayersusecase.TaxpayerProfile{}, nil
}

func (aiTaxpayerQueriesStub) OwnsRFC(context.Context, string, string) (bool, error) {
	return false, nil
}

type categoryCodeReaderStub struct{}

func (categoryCodeReaderStub) CategoryCodes(context.Context, string) ([]string, error) {
	return []string{"software"}, nil
}

var _ expensesusecase.CategoryCodeReader = categoryCodeReaderStub{}
