package config_test

import (
	"context"
	"fmt"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

func TestLoadAI(t *testing.T) {
	tests := []struct {
		name    string
		env     map[string]string
		want    config.AI
		wantErr string
	}{
		{name: "defaults", env: map[string]string{}, want: config.AI{Provider: "anthropic", ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5", BaseURL: "https://api.anthropic.com", Prices: config.DefaultAIPrices(), RequestTimeout: 20 * time.Second, MaxRetries: 1, TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000, MaxInflightPerUser: 2, PerMinuteCallLimit: 6, CircuitFailureThreshold: 5, CircuitCooldown: time.Minute, MaxConcurrentDecodes: 2, ExtractRequestTimeout: 26 * time.Second}},
		{name: "fake provider accepted in dev", env: map[string]string{"APP_ENV": "dev", "AI_PROVIDER": "fake"}, want: config.AI{Provider: "fake", ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5", BaseURL: "https://api.anthropic.com", Prices: config.DefaultAIPrices(), RequestTimeout: 20 * time.Second, MaxRetries: 1, TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000, MaxInflightPerUser: 2, PerMinuteCallLimit: 6, CircuitFailureThreshold: 5, CircuitCooldown: time.Minute, MaxConcurrentDecodes: 2, ExtractRequestTimeout: 26 * time.Second}},
		{name: "fake provider rejected in staging", env: map[string]string{"APP_ENV": "staging", "AI_PROVIDER": "fake"}, wantErr: "AI_PROVIDER=fake is allowed only when APP_ENV=dev"},
		{name: "fake provider rejected in production", env: map[string]string{"APP_ENV": "production", "AI_PROVIDER": "fake"}, wantErr: "AI_PROVIDER=fake is allowed only when APP_ENV=dev"},
		{name: "overrides", env: map[string]string{"ANTHROPIC_API_KEY": "runtime-secret-value", "AI_CONSENT_VERSION": "2027-01-v2", "AI_EXTRACT_MODEL": "custom", "AI_ESCALATION_MODEL": "other", "AI_BASE_URL": "https://provider.example/v1", "AI_PRICES": `{"custom":{"input":1,"output":2,"cache_read":3,"cache_write":4},"other":{"input":5,"output":6,"cache_read":7,"cache_write":8}}`, "AI_REQUEST_TIMEOUT": "9s", "AI_EXTRACT_REQUEST_TIMEOUT": "25s", "AI_MAX_CONCURRENT_DECODES": "4", "AI_MAX_RETRIES": "3", "AI_TRIAL_SCAN_LIMIT": "5", "AI_TRIAL_ADVICE_LIMIT": "6", "AI_PAID_SCAN_LIMIT": "100", "AI_PAID_ADVICE_LIMIT": "101", "AI_TRIAL_DAILY_CALL_LIMIT": "15", "AI_PAID_DAILY_CALL_LIMIT": "50", "AI_USER_DAILY_COST_CAP_MICRO_USD": "1200000", "AI_GLOBAL_DAILY_COST_CAP_MICRO_USD": "35000000", "AI_MAX_INFLIGHT_PER_USER": "3", "AI_PER_MINUTE_CALL_LIMIT": "9", "AI_CIRCUIT_FAILURE_THRESHOLD": "8", "AI_CIRCUIT_COOLDOWN": "90s"}, want: config.AI{Provider: "anthropic", APIKey: config.NewSecret("runtime-secret-value"), ConsentVersion: "2027-01-v2", ExtractModel: "custom", EscalationModel: "other", BaseURL: "https://provider.example/v1", Prices: map[string]config.AIModelPrice{"custom": {Input: 1, Output: 2, CacheRead: 3, CacheWrite: 4}, "other": {Input: 5, Output: 6, CacheRead: 7, CacheWrite: 8}}, RequestTimeout: 9 * time.Second, ExtractRequestTimeout: 25 * time.Second, MaxRetries: 3, TrialScanLimit: 5, TrialAdviceLimit: 6, PaidScanLimit: 100, PaidAdviceLimit: 101, TrialDailyCallLimit: 15, PaidDailyCallLimit: 50, UserDailyCostCapMicroUSD: 1_200_000, GlobalDailyCostCapMicroUSD: 35_000_000, MaxInflightPerUser: 3, MaxConcurrentDecodes: 4, PerMinuteCallLimit: 9, CircuitFailureThreshold: 8, CircuitCooldown: 90 * time.Second}},
		{name: "bad timeout", env: map[string]string{"AI_REQUEST_TIMEOUT": "soon"}, wantErr: "AI_REQUEST_TIMEOUT"},
		{name: "extraction timeout must be below write timeout", env: map[string]string{"AI_EXTRACT_REQUEST_TIMEOUT": "30s"}, wantErr: "AI_EXTRACT_REQUEST_TIMEOUT"},
		{name: "extraction timeout leaves headroom for post-call reads", env: map[string]string{"AI_EXTRACT_REQUEST_TIMEOUT": "28s"}, wantErr: "AI_EXTRACT_REQUEST_TIMEOUT"},
		{name: "bad decode concurrency", env: map[string]string{"AI_MAX_CONCURRENT_DECODES": "0"}, wantErr: "AI_MAX_CONCURRENT_DECODES"},
		{name: "bad retries", env: map[string]string{"AI_MAX_RETRIES": "-1"}, wantErr: "AI_MAX_RETRIES"},
		{name: "bad quota limit", env: map[string]string{"AI_TRIAL_SCAN_LIMIT": "0"}, wantErr: "AI_TRIAL_SCAN_LIMIT"},
		{name: "bad in-flight limit", env: map[string]string{"AI_MAX_INFLIGHT_PER_USER": "0"}, wantErr: "AI_MAX_INFLIGHT_PER_USER"},
		{name: "bad per-minute limit", env: map[string]string{"AI_PER_MINUTE_CALL_LIMIT": "0"}, wantErr: "AI_PER_MINUTE_CALL_LIMIT"},
		{name: "bad user cost cap", env: map[string]string{"AI_USER_DAILY_COST_CAP_MICRO_USD": "0"}, wantErr: "AI_USER_DAILY_COST_CAP_MICRO_USD"},
		{name: "user cost cap above bound", env: map[string]string{"AI_USER_DAILY_COST_CAP_MICRO_USD": "1000000000001"}, wantErr: "AI_USER_DAILY_COST_CAP_MICRO_USD"},
		{name: "bad global cost cap", env: map[string]string{"AI_GLOBAL_DAILY_COST_CAP_MICRO_USD": "-1"}, wantErr: "AI_GLOBAL_DAILY_COST_CAP_MICRO_USD"},
		{name: "bad circuit threshold", env: map[string]string{"AI_CIRCUIT_FAILURE_THRESHOLD": "0"}, wantErr: "AI_CIRCUIT_FAILURE_THRESHOLD"},
		{name: "circuit threshold above bound", env: map[string]string{"AI_CIRCUIT_FAILURE_THRESHOLD": "1000001"}, wantErr: "AI_CIRCUIT_FAILURE_THRESHOLD"},
		{name: "bad circuit cooldown", env: map[string]string{"AI_CIRCUIT_COOLDOWN": "soon"}, wantErr: "AI_CIRCUIT_COOLDOWN"},
		{name: "empty model", env: map[string]string{"AI_EXTRACT_MODEL": "  "}, wantErr: "must be non-empty"},
		{name: "invalid base URL", env: map[string]string{"AI_BASE_URL": "http://provider.example"}, wantErr: "must be an https URL"},
		{name: "invalid prices", env: map[string]string{"AI_PRICES": `{"model":{"input":-1}}`}, wantErr: "AI_PRICES"},
		{name: "empty consent version", env: map[string]string{"AI_CONSENT_VERSION": ""}, wantErr: "AI_CONSENT_VERSION"},
		{name: "AI required flag", env: map[string]string{"AI_PROVIDER_REQUIRED": "true"}, want: config.AI{Required: true, Provider: "anthropic", ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5", BaseURL: "https://api.anthropic.com", Prices: config.DefaultAIPrices(), RequestTimeout: 20 * time.Second, MaxRetries: 1, TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000, MaxInflightPerUser: 2, PerMinuteCallLimit: 6, CircuitFailureThreshold: 5, CircuitCooldown: time.Minute, MaxConcurrentDecodes: 2, ExtractRequestTimeout: 26 * time.Second}},
		{name: "AI required false", env: map[string]string{"AI_PROVIDER_REQUIRED": "false"}, want: config.AI{Provider: "anthropic", ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5", BaseURL: "https://api.anthropic.com", Prices: config.DefaultAIPrices(), RequestTimeout: 20 * time.Second, MaxRetries: 1, TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000, MaxInflightPerUser: 2, PerMinuteCallLimit: 6, CircuitFailureThreshold: 5, CircuitCooldown: time.Minute, MaxConcurrentDecodes: 2, ExtractRequestTimeout: 26 * time.Second}},
		{name: "AI required not a boolean", env: map[string]string{"AI_PROVIDER_REQUIRED": "maybe"}, wantErr: "AI_PROVIDER_REQUIRED"},
		{name: "consent version too long", env: map[string]string{"AI_CONSENT_VERSION": "123456789012345678901234567890123"}, wantErr: "AI_CONSENT_VERSION"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			lookup := lookupFrom(tt.env)
			got, err := config.LoadAI(context.Background(), lookup, config.NewEnvSecrets(lookup))
			if tt.wantErr != "" {
				require.ErrorContains(t, err, tt.wantErr)
				return
			}
			require.NoError(t, err)
			require.Equal(t, tt.want, got)
			if got.APIKey.Reveal() != "" {
				require.NotContains(t, fmt.Sprintf("%+v", got), got.APIKey.Reveal())
				require.NotContains(t, got.APIKey.String(), got.APIKey.Reveal())
			}
		})
	}
}
