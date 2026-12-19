package config_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

// dbURL is a fixture: tests check it is never printed. Its sslmode passes the
// staging/production TLS guard (RequireVerifiedDatabaseTLS).
const dbURL = "postgres://fixture@db.invalid/s3cr3t?sslmode=verify-ca" // no credential: GitGuardian-safe

func lookupFrom(env map[string]string) config.Lookup {
	return func(key string) (string, bool) {
		v, ok := env[key]
		return v, ok
	}
}

type stubSecrets map[string]error

func (s stubSecrets) Secret(_ context.Context, name string) (config.Secret, error) {
	if err, ok := s[name]; ok {
		return config.Secret{}, err
	}
	return config.NewSecret(dbURL), nil
}

func TestLoad(t *testing.T) {
	tests := []struct {
		name    string
		env     map[string]string
		secrets config.SecretSource
		want    config.Config
	}{
		{
			name:    "defaults",
			env:     map[string]string{"APP_ENV": "dev", "DATABASE_URL": dbURL},
			secrets: nil,
			want: config.Config{
				Env: config.EnvDev, HTTPAddr: ":8080", LogLevel: slog.LevelInfo,
				RateLimit: config.RateLimit{PerSecond: 10, Burst: 20}, TrustedProxyHops: 0,
				RequestTimeout: 10 * time.Second,
				AI:             config.AI{Provider: "anthropic", ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5", BaseURL: "https://api.anthropic.com", Prices: config.DefaultAIPrices(), RequestTimeout: 20 * time.Second, MaxRetries: 1, TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000, MaxInflightPerUser: 2, PerMinuteCallLimit: 6, CircuitFailureThreshold: 5, CircuitCooldown: time.Minute, MaxConcurrentDecodes: 2, ExtractRequestTimeout: 26 * time.Second},
			},
		},
		{
			name: "overrides",
			env: map[string]string{
				"APP_ENV": "production", "PORT": "9090", "LOG_LEVEL": "debug",
				"RATE_LIMIT_RPS": "5", "RATE_LIMIT_BURST": "7", "TRUSTED_PROXY_HOPS": "1",
				"REQUEST_TIMEOUT": "4s",
			},
			secrets: stubSecrets{},
			want: config.Config{
				Env: config.EnvProduction, HTTPAddr: ":9090", LogLevel: slog.LevelDebug,
				RateLimit: config.RateLimit{PerSecond: 5, Burst: 7}, TrustedProxyHops: 1,
				RequestTimeout: 4 * time.Second,
				AI:             config.AI{Provider: "anthropic", ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5", BaseURL: "https://api.anthropic.com", Prices: config.DefaultAIPrices(), RequestTimeout: 20 * time.Second, MaxRetries: 1, TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000, MaxInflightPerUser: 2, PerMinuteCallLimit: 6, CircuitFailureThreshold: 5, CircuitCooldown: time.Minute, MaxConcurrentDecodes: 2, ExtractRequestTimeout: 26 * time.Second},
			},
		},
		{
			name:    "staging with warn level",
			env:     map[string]string{"APP_ENV": "staging", "LOG_LEVEL": "WARN", "TRUSTED_PROXY_HOPS": "0"},
			secrets: stubSecrets{},
			want: config.Config{
				Env: config.EnvStaging, HTTPAddr: ":8080", LogLevel: slog.LevelWarn,
				RateLimit:      config.RateLimit{PerSecond: 10, Burst: 20},
				RequestTimeout: 10 * time.Second,
				AI:             config.AI{Provider: "anthropic", ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5", BaseURL: "https://api.anthropic.com", Prices: config.DefaultAIPrices(), RequestTimeout: 20 * time.Second, MaxRetries: 1, TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000, MaxInflightPerUser: 2, PerMinuteCallLimit: 6, CircuitFailureThreshold: 5, CircuitCooldown: time.Minute, MaxConcurrentDecodes: 2, ExtractRequestTimeout: 26 * time.Second},
			},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			lookup := lookupFrom(tt.env)
			secrets := tt.secrets
			if secrets == nil {
				secrets = config.NewEnvSecrets(lookup)
			}

			got, err := config.Load(context.Background(), lookup, secrets)

			require.NoError(t, err)
			assert.Equal(t, dbURL, got.DatabaseURL.Reveal())
			got.DatabaseURL = config.Secret{}
			assert.Equal(t, tt.want, got)
		})
	}
}

func TestLoad_errors(t *testing.T) {
	errBackend := errors.New("secret manager: permission denied")
	tests := []struct {
		name     string
		env      map[string]string
		secrets  stubSecrets
		wantErrs []string
		wantIs   error
	}{
		{
			name:     "missing APP_ENV",
			env:      map[string]string{},
			wantErrs: []string{"APP_ENV is required"},
		},
		{
			name:     "unknown APP_ENV",
			env:      map[string]string{"APP_ENV": "qa"},
			wantErrs: []string{`APP_ENV "qa" is not one of dev, staging, production`},
		},
		{
			name:     "bad LOG_LEVEL",
			env:      map[string]string{"APP_ENV": "dev", "LOG_LEVEL": "loud"},
			wantErrs: []string{`LOG_LEVEL "loud"`},
		},
		{
			name:     "non-numeric PORT",
			env:      map[string]string{"APP_ENV": "dev", "PORT": "http"},
			wantErrs: []string{`PORT "http" is not a TCP port`},
		},
		{
			name:     "PORT out of range",
			env:      map[string]string{"APP_ENV": "dev", "PORT": "70000"},
			wantErrs: []string{`PORT "70000" is not a TCP port`},
		},
		{
			name:     "non-numeric RATE_LIMIT_RPS",
			env:      map[string]string{"APP_ENV": "dev", "RATE_LIMIT_RPS": "fast"},
			wantErrs: []string{`RATE_LIMIT_RPS "fast" is not an integer in [1, 10000]`},
		},
		{
			name:     "zero RATE_LIMIT_RPS",
			env:      map[string]string{"APP_ENV": "dev", "RATE_LIMIT_RPS": "0"},
			wantErrs: []string{`RATE_LIMIT_RPS "0" is not an integer in [1, 10000]`},
		},
		{
			name:     "RATE_LIMIT_BURST out of range",
			env:      map[string]string{"APP_ENV": "dev", "RATE_LIMIT_BURST": "10001"},
			wantErrs: []string{`RATE_LIMIT_BURST "10001" is not an integer in [1, 10000]`},
		},
		{
			name:     "negative TRUSTED_PROXY_HOPS",
			env:      map[string]string{"APP_ENV": "dev", "TRUSTED_PROXY_HOPS": "-1"},
			wantErrs: []string{`TRUSTED_PROXY_HOPS "-1" is not an integer in [0, 10]`},
		},
		{
			// Behind a load balancer every request shares the proxy's peer
			// address, so a silent default of 0 would put all clients in one
			// rate-limit bucket. Outside dev the hop count must be explicit.
			name:     "TRUSTED_PROXY_HOPS unset in staging",
			env:      map[string]string{"APP_ENV": "staging"},
			wantErrs: []string{"TRUSTED_PROXY_HOPS is required when APP_ENV is staging"},
		},
		{
			name:     "TRUSTED_PROXY_HOPS empty in production",
			env:      map[string]string{"APP_ENV": "production", "TRUSTED_PROXY_HOPS": ""},
			wantErrs: []string{"TRUSTED_PROXY_HOPS is required when APP_ENV is production"},
		},
		{
			name:     "REQUEST_TIMEOUT not a duration",
			env:      map[string]string{"APP_ENV": "dev", "REQUEST_TIMEOUT": "10"},
			wantErrs: []string{`REQUEST_TIMEOUT "10" is not a duration in [1s, 25s]`},
		},
		{
			// It must stay under the server's 30 s WriteTimeout, so the client
			// still receives the 500 the deadline produces.
			name:     "REQUEST_TIMEOUT above the bound",
			env:      map[string]string{"APP_ENV": "dev", "REQUEST_TIMEOUT": "30s"},
			wantErrs: []string{`REQUEST_TIMEOUT "30s" is not a duration in [1s, 25s]`},
		},
		{
			name:     "REQUEST_TIMEOUT below the bound",
			env:      map[string]string{"APP_ENV": "dev", "REQUEST_TIMEOUT": "500ms"},
			wantErrs: []string{`REQUEST_TIMEOUT "500ms" is not a duration in [1s, 25s]`},
		},
		{
			name:     "missing secret",
			env:      map[string]string{"APP_ENV": "dev"},
			secrets:  stubSecrets{"DATABASE_URL": config.ErrSecretNotFound},
			wantErrs: []string{"secret DATABASE_URL"},
			wantIs:   config.ErrSecretNotFound,
		},
		{
			name:     "secret backend failure is wrapped",
			env:      map[string]string{"APP_ENV": "dev"},
			secrets:  stubSecrets{"DATABASE_URL": errBackend},
			wantErrs: []string{"secret DATABASE_URL"},
			wantIs:   errBackend,
		},
		{
			name:     "every problem reported at once",
			env:      map[string]string{"PORT": "0", "LOG_LEVEL": "x"},
			secrets:  stubSecrets{"DATABASE_URL": config.ErrSecretNotFound},
			wantErrs: []string{"APP_ENV is required", "PORT", "LOG_LEVEL", "secret DATABASE_URL"},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			secrets := tt.secrets
			if secrets == nil {
				secrets = stubSecrets{}
			}

			_, err := config.Load(context.Background(), lookupFrom(tt.env), secrets)

			require.Error(t, err)
			for _, want := range tt.wantErrs {
				assert.ErrorContains(t, err, want)
			}
			if tt.wantIs != nil {
				assert.ErrorIs(t, err, tt.wantIs)
			}
			assert.NotContains(t, err.Error(), "s3cr3t")
		})
	}
}

// SUBSCRIPTIONS_DATABASE_URL (the cc_webhook pool) has one source,
// Config.Subscriptions.DatabaseURL: absent while the module is unconfigured, and
// held to verified TLS outside dev once it is configured.
func TestLoad_subscriptionsDatabaseURL(t *testing.T) {
	subscriptionsEnv := map[string]string{
		"REVENUECAT_PROJECT_ID":            "project-123",
		"REVENUECAT_ACCEPTED_ENVIRONMENTS": "SANDBOX,PRODUCTION",
		"REVENUECAT_PRODUCT_PERIODS":       "cc_pro_monthly=monthly",
		"REVENUECAT_ENTITLEMENT_ID":        "pro",
	}
	subscriptionsSecrets := func(subscriptionsDSN string) secretValues {
		return secretValues{
			"DATABASE_URL":                      dbURL,
			"SUBSCRIPTIONS_DATABASE_URL":        subscriptionsDSN,
			"REVENUECAT_API_KEY":                "api-key-fixture",
			"REVENUECAT_WEBHOOK_AUTH":           "webhook-auth-fixture",
			"REVENUECAT_WEBHOOK_SIGNING_SECRET": "signing-secret-fixture",
		}
	}

	t.Run("optional while the module is unconfigured", func(t *testing.T) {
		cfg, err := config.Load(context.Background(),
			lookupFrom(map[string]string{"APP_ENV": "production", "TRUSTED_PROXY_HOPS": "0"}),
			secretValues{"DATABASE_URL": dbURL})

		require.NoError(t, err)
		assert.False(t, cfg.Subscriptions.Enabled)
		assert.True(t, cfg.Subscriptions.DatabaseURL.IsZero())
	})

	t.Run("loaded into Subscriptions when configured", func(t *testing.T) {
		cfg, err := config.Load(context.Background(),
			lookupFrom(mergeEnv(subscriptionsEnv, map[string]string{"APP_ENV": "production", "TRUSTED_PROXY_HOPS": "0"})),
			subscriptionsSecrets(dbURL))

		require.NoError(t, err)
		assert.Equal(t, dbURL, cfg.Subscriptions.DatabaseURL.Reveal())
	})

	t.Run("verified TLS required in production", func(t *testing.T) {
		_, err := config.Load(context.Background(),
			lookupFrom(mergeEnv(subscriptionsEnv, map[string]string{"APP_ENV": "production", "TRUSTED_PROXY_HOPS": "0"})),
			subscriptionsSecrets("postgres://cc_webhook@db.invalid/db?sslmode=require"))

		require.ErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)
		assert.ErrorContains(t, err, "SUBSCRIPTIONS_DATABASE_URL")
	})
}

func TestEnvSecrets(t *testing.T) {
	tests := []struct {
		name    string
		env     map[string]string
		want    string
		wantErr error
	}{
		{name: "present", env: map[string]string{"DATABASE_URL": dbURL}, want: dbURL},
		{name: "absent", env: map[string]string{}, wantErr: config.ErrSecretNotFound},
		{name: "empty counts as absent", env: map[string]string{"DATABASE_URL": ""}, wantErr: config.ErrSecretNotFound},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := config.NewEnvSecrets(lookupFrom(tt.env)).Secret(context.Background(), "DATABASE_URL")

			if tt.wantErr != nil {
				require.ErrorIs(t, err, tt.wantErr)
				return
			}
			require.NoError(t, err)
			assert.Equal(t, tt.want, got.Reveal())
		})
	}
}

// TestSecret_neverPrinted covers every way a value usually escapes into logs.
func TestSecret_neverPrinted(t *testing.T) {
	s := config.NewSecret(dbURL)
	jsonBytes, err := json.Marshal(struct{ URL config.Secret }{s})
	require.NoError(t, err)
	var logBuf bytes.Buffer
	slog.New(slog.NewJSONHandler(&logBuf, nil)).Info("loaded", "db", s)

	rendered := map[string]string{
		"%v":   fmt.Sprintf("%v", s),
		"%s":   fmt.Sprintf("%s", s),
		"%+v":  fmt.Sprintf("%+v", s),
		"%#v":  fmt.Sprintf("%#v", s),
		"%x":   fmt.Sprintf("%x", s),
		"str":  s.String(),
		"json": string(jsonBytes),
		"slog": logBuf.String(),
	}
	for name, out := range rendered {
		t.Run(name, func(t *testing.T) {
			assert.NotContains(t, out, "s3cr3t")
			assert.Contains(t, out, config.Redacted)
		})
	}
}

func TestSecret_IsZero(t *testing.T) {
	assert.True(t, config.Secret{}.IsZero())
	assert.False(t, config.NewSecret("x").IsZero())
}
