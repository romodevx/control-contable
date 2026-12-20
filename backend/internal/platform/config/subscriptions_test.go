package config_test

import (
	"context"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

// Fixtures with no secret-like entropy: a 39-byte bearer, and user hashes (32
// lowercase hex characters, the userhash format).
var (
	webhookAuthFixture = strings.Repeat("webhook-auth-", 3)
	hashA              = strings.Repeat("a", 32)
	hashB              = strings.Repeat("b", 32)
)

func TestLoadSubscriptions(t *testing.T) {
	base := map[string]string{
		"REVENUECAT_PROJECT_ID":             "project-123",
		"REVENUECAT_ACCEPTED_ENVIRONMENTS":  "SANDBOX,PRODUCTION",
		"REVENUECAT_PRODUCT_PERIODS":        "cc_pro_weekly=weekly,cc_pro_monthly=monthly,cc_pro_yearly=yearly",
		"REVENUECAT_ENTITLEMENT_ID":         "pro",
		"REVENUECAT_SANDBOX_ALLOWED_USERS":  hashA + "," + hashB,
		"REVENUECAT_API_KEY":                "api-key-fixture",
		"REVENUECAT_WEBHOOK_AUTH":           webhookAuthFixture,
		"REVENUECAT_WEBHOOK_SIGNING_SECRET": "signing-secret-fixture",
	}
	tests := []struct {
		name    string
		env     map[string]string
		secrets config.SecretSource
		want    config.Subscriptions
		wantErr string
	}{
		{
			name:    "unconfigured module is accepted in production",
			env:     map[string]string{"APP_ENV": "production"},
			secrets: secretValues{},
			want:    config.Subscriptions{},
		},
		{
			name: "complete live configuration accepts configured environments and product periods",
			env:  mergeEnv(base, map[string]string{"APP_ENV": "production"}),
			secrets: secretValues(map[string]string{
				"SUBSCRIPTIONS_DATABASE_URL":        dbURL,
				"REVENUECAT_API_KEY":                "api-key-fixture",
				"REVENUECAT_WEBHOOK_AUTH":           webhookAuthFixture,
				"REVENUECAT_WEBHOOK_SIGNING_SECRET": "signing-secret-fixture",
			}),
			want: config.Subscriptions{
				Enabled: true, Mode: "live", DatabaseURL: config.NewSecret(dbURL),
				APIKey: config.NewSecret("api-key-fixture"), WebhookAuth: config.NewSecret(webhookAuthFixture),
				SigningSecret: config.NewSecret("signing-secret-fixture"), ProjectID: "project-123",
				AcceptedEnvironments: []string{"SANDBOX", "PRODUCTION"},
				ProductPeriods:       map[string]string{"cc_pro_weekly": "weekly", "cc_pro_monthly": "monthly", "cc_pro_yearly": "yearly"},
				EntitlementID:        "pro", SandboxAllowedUsers: []string{hashA, hashB},
			},
		},
		{
			// Carry (M7-2 review): the fake replaces RevenueCat, not the database. The
			// cc_webhook pool must open in the dev stack, and a dev-only fake base URL
			// is read in fake mode only.
			name: "fake mode in dev loads the webhook database and needs no live secret",
			env: mergeEnv(map[string]string{"APP_ENV": "dev", "REVENUECAT_MODE": "fake"}, map[string]string{
				"REVENUECAT_PROJECT_ID":      "project-dev",
				"REVENUECAT_PRODUCT_PERIODS": "cc_pro_monthly=monthly",
				"REVENUECAT_ENTITLEMENT_ID":  "pro",
				"REVENUECAT_FAKE_BASE_URL":   "http://127.0.0.1:8099",
			}),
			secrets: secretValues(map[string]string{"SUBSCRIPTIONS_DATABASE_URL": dbURL, "REVENUECAT_WEBHOOK_AUTH": webhookAuthFixture}),
			want: config.Subscriptions{
				Enabled: true, Mode: "fake", DatabaseURL: config.NewSecret(dbURL), WebhookAuth: config.NewSecret(webhookAuthFixture),
				ProjectID: "project-dev", AcceptedEnvironments: []string{"SANDBOX"},
				ProductPeriods: map[string]string{"cc_pro_monthly": "monthly"}, EntitlementID: "pro",
				FakeBaseURL: "http://127.0.0.1:8099",
			},
		},
		{
			name: "fake mode defaults the fake base URL",
			env: mergeEnv(map[string]string{"APP_ENV": "dev", "REVENUECAT_MODE": "fake"}, map[string]string{
				"REVENUECAT_PROJECT_ID":      "project-dev",
				"REVENUECAT_PRODUCT_PERIODS": "cc_pro_monthly=monthly",
				"REVENUECAT_ENTITLEMENT_ID":  "pro",
			}),
			secrets: secretValues(map[string]string{"SUBSCRIPTIONS_DATABASE_URL": dbURL}),
			want: config.Subscriptions{
				Enabled: true, Mode: "fake", DatabaseURL: config.NewSecret(dbURL),
				ProjectID: "project-dev", AcceptedEnvironments: []string{"SANDBOX"},
				ProductPeriods: map[string]string{"cc_pro_monthly": "monthly"}, EntitlementID: "pro",
				FakeBaseURL: "http://127.0.0.1:8081",
			},
		},
		{
			name: "fake mode still needs the webhook database",
			env: mergeEnv(map[string]string{"APP_ENV": "dev", "REVENUECAT_MODE": "fake"}, map[string]string{
				"REVENUECAT_PROJECT_ID":      "project-dev",
				"REVENUECAT_PRODUCT_PERIODS": "cc_pro_monthly=monthly",
				"REVENUECAT_ENTITLEMENT_ID":  "pro",
			}),
			secrets: missingSubscriptionSecrets(),
			wantErr: "secret SUBSCRIPTIONS_DATABASE_URL is required",
		},
		{
			name: "live mode ignores the fake base URL",
			env: mergeEnv(base, map[string]string{
				"APP_ENV": "production", "REVENUECAT_FAKE_BASE_URL": "http://127.0.0.1:8099",
			}),
			secrets: fullSubscriptionSecrets(),
			want: config.Subscriptions{
				Enabled: true, Mode: "live", DatabaseURL: config.NewSecret(dbURL),
				APIKey: config.NewSecret("api-key-fixture"), WebhookAuth: config.NewSecret(webhookAuthFixture),
				SigningSecret: config.NewSecret("signing-secret-fixture"), ProjectID: "project-123",
				AcceptedEnvironments: []string{"SANDBOX", "PRODUCTION"},
				ProductPeriods:       map[string]string{"cc_pro_weekly": "weekly", "cc_pro_monthly": "monthly", "cc_pro_yearly": "yearly"},
				EntitlementID:        "pro", SandboxAllowedUsers: []string{hashA, hashB},
			},
		},
		{
			name:    "fake mode is rejected in staging",
			env:     mergeEnv(base, map[string]string{"APP_ENV": "staging", "REVENUECAT_MODE": "fake"}),
			secrets: fullSubscriptionSecrets(),
			wantErr: "REVENUECAT_MODE=fake is allowed only when APP_ENV=dev",
		},
		{
			name:    "fake mode is rejected in production",
			env:     mergeEnv(base, map[string]string{"APP_ENV": "production", "REVENUECAT_MODE": "fake"}),
			secrets: fullSubscriptionSecrets(),
			wantErr: "REVENUECAT_MODE=fake is allowed only when APP_ENV=dev",
		},
		{
			name:    "base URL variable is not configuration",
			env:     map[string]string{"APP_ENV": "production", "REVENUECAT_BASE_URL": "https://unexpected.invalid"},
			secrets: secretValues{},
			want:    config.Subscriptions{},
		},
		{
			name: "signing secret is required outside dev",
			env: mergeEnv(base, map[string]string{
				"APP_ENV": "staging", "REVENUECAT_ACCEPTED_ENVIRONMENTS": "SANDBOX",
			}),
			secrets: secretValues(map[string]string{
				"SUBSCRIPTIONS_DATABASE_URL": dbURL,
				"REVENUECAT_API_KEY":         "api-key-fixture",
				"REVENUECAT_WEBHOOK_AUTH":    webhookAuthFixture,
			}),
			wantErr: "secret REVENUECAT_WEBHOOK_SIGNING_SECRET is required",
		},
		{
			name: "signing secret is required in production",
			env:  mergeEnv(base, map[string]string{"APP_ENV": "production"}),
			secrets: secretValues(map[string]string{
				"SUBSCRIPTIONS_DATABASE_URL": dbURL,
				"REVENUECAT_API_KEY":         "api-key-fixture",
				"REVENUECAT_WEBHOOK_AUTH":    webhookAuthFixture,
			}),
			wantErr: "secret REVENUECAT_WEBHOOK_SIGNING_SECRET is required",
		},
		{
			name:    "invalid product period is rejected",
			env:     mergeEnv(base, map[string]string{"APP_ENV": "production", "REVENUECAT_PRODUCT_PERIODS": "cc_pro_monthly=daily"}),
			secrets: fullSubscriptionSecrets(),
			wantErr: "REVENUECAT_PRODUCT_PERIODS",
		},
		{
			name:    "duplicate product id is rejected",
			env:     mergeEnv(base, map[string]string{"APP_ENV": "production", "REVENUECAT_PRODUCT_PERIODS": "cc_pro_monthly=monthly,cc_pro_monthly=yearly"}),
			secrets: fullSubscriptionSecrets(),
			wantErr: "REVENUECAT_PRODUCT_PERIODS",
		},
		{
			name:    "unknown accepted environment is rejected",
			env:     mergeEnv(base, map[string]string{"APP_ENV": "production", "REVENUECAT_ACCEPTED_ENVIRONMENTS": "SANDBOX,TEST"}),
			secrets: fullSubscriptionSecrets(),
			wantErr: "REVENUECAT_ACCEPTED_ENVIRONMENTS",
		},
		{
			name: "staging accepts sandbox only",
			env: mergeEnv(base, map[string]string{
				"APP_ENV": "staging", "REVENUECAT_ACCEPTED_ENVIRONMENTS": "SANDBOX,PRODUCTION",
			}),
			secrets: fullSubscriptionSecrets(),
			wantErr: "REVENUECAT_ACCEPTED_ENVIRONMENTS is invalid for APP_ENV=staging",
		},
		{
			name: "production accepts sandbox and production",
			env: mergeEnv(base, map[string]string{
				"APP_ENV": "production", "REVENUECAT_ACCEPTED_ENVIRONMENTS": "SANDBOX",
			}),
			secrets: fullSubscriptionSecrets(),
			wantErr: "REVENUECAT_ACCEPTED_ENVIRONMENTS is invalid for APP_ENV=production",
		},
		{
			// Security review M7-3: a pasted raw UUID or a typo was accepted and never
			// matched; every entry must be a user hash (32 lowercase hex characters).
			name:    "sandbox allowlist entries must be user hashes",
			env:     mergeEnv(base, map[string]string{"APP_ENV": "production", "REVENUECAT_SANDBOX_ALLOWED_USERS": "0199d4a2-7c1e-7b3a-9f10-2c5e8a1b4d01"}),
			secrets: fullSubscriptionSecrets(),
			wantErr: "REVENUECAT_SANDBOX_ALLOWED_USERS entries must be 32 lowercase hex characters",
		},
		{
			name:    "sandbox allowlist hashes are lowercase",
			env:     mergeEnv(base, map[string]string{"APP_ENV": "production", "REVENUECAT_SANDBOX_ALLOWED_USERS": strings.ToUpper(hashA)}),
			secrets: fullSubscriptionSecrets(),
			wantErr: "REVENUECAT_SANDBOX_ALLOWED_USERS entries must be 32 lowercase hex characters",
		},
		{
			// Security review M7-3 L3.
			name: "webhook bearer under 32 bytes is rejected outside dev",
			env:  mergeEnv(base, map[string]string{"APP_ENV": "production"}),
			secrets: secretValues(map[string]string{
				"SUBSCRIPTIONS_DATABASE_URL": dbURL, "REVENUECAT_API_KEY": "api-key-fixture",
				"REVENUECAT_WEBHOOK_AUTH": "short-bearer", "REVENUECAT_WEBHOOK_SIGNING_SECRET": "signing-secret-fixture",
			}),
			wantErr: "secret REVENUECAT_WEBHOOK_AUTH must be at least 32 bytes",
		},
		{
			name: "previous webhook bearer under 32 bytes is rejected outside dev",
			env:  mergeEnv(base, map[string]string{"APP_ENV": "production"}),
			secrets: secretValues(map[string]string{
				"SUBSCRIPTIONS_DATABASE_URL": dbURL, "REVENUECAT_API_KEY": "api-key-fixture",
				"REVENUECAT_WEBHOOK_AUTH": webhookAuthFixture, "REVENUECAT_WEBHOOK_AUTH_PREVIOUS": "short-bearer",
				"REVENUECAT_WEBHOOK_SIGNING_SECRET": "signing-secret-fixture",
			}),
			wantErr: "secret REVENUECAT_WEBHOOK_AUTH_PREVIOUS must be at least 32 bytes",
		},
		{
			name: "previous webhook bearer equal to the current one is rejected",
			env:  mergeEnv(base, map[string]string{"APP_ENV": "production"}),
			secrets: secretValues(map[string]string{
				"SUBSCRIPTIONS_DATABASE_URL": dbURL, "REVENUECAT_API_KEY": "api-key-fixture",
				"REVENUECAT_WEBHOOK_AUTH": webhookAuthFixture, "REVENUECAT_WEBHOOK_AUTH_PREVIOUS": webhookAuthFixture,
				"REVENUECAT_WEBHOOK_SIGNING_SECRET": "signing-secret-fixture",
			}),
			wantErr: "REVENUECAT_WEBHOOK_AUTH_PREVIOUS must differ from REVENUECAT_WEBHOOK_AUTH",
		},
		{
			name: "dev accepts a short webhook bearer",
			env: map[string]string{
				"APP_ENV": "dev", "REVENUECAT_PROJECT_ID": "project-dev", "REVENUECAT_PRODUCT_PERIODS": "cc_pro_monthly=monthly",
				"REVENUECAT_ENTITLEMENT_ID": "pro",
			},
			secrets: secretValues(map[string]string{
				"SUBSCRIPTIONS_DATABASE_URL": dbURL, "REVENUECAT_API_KEY": "api-key-fixture", "REVENUECAT_WEBHOOK_AUTH": "dev-bearer",
			}),
			want: config.Subscriptions{
				Enabled: true, Mode: "live", DatabaseURL: config.NewSecret(dbURL), APIKey: config.NewSecret("api-key-fixture"),
				WebhookAuth: config.NewSecret("dev-bearer"), ProjectID: "project-dev", AcceptedEnvironments: []string{"SANDBOX"},
				ProductPeriods: map[string]string{"cc_pro_monthly": "monthly"}, EntitlementID: "pro",
			},
		},
		{
			name:    "partial live configuration is rejected",
			env:     map[string]string{"APP_ENV": "production", "REVENUECAT_PROJECT_ID": "project-123"},
			secrets: missingSubscriptionSecrets(),
			wantErr: "REVENUECAT_ACCEPTED_ENVIRONMENTS",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := config.LoadSubscriptions(context.Background(), lookupFrom(tt.env), tt.secrets)
			if tt.wantErr != "" {
				require.ErrorContains(t, err, tt.wantErr)
				return
			}
			require.NoError(t, err)
			require.Equal(t, tt.want, got)
		})
	}
}

func TestLoadWorkerSubscriptionsDoesNotRequireWebhookSecrets(t *testing.T) {
	env := mergeEnv(map[string]string{"APP_ENV": "staging"}, map[string]string{
		"REVENUECAT_PROJECT_ID":            "project-123",
		"REVENUECAT_ACCEPTED_ENVIRONMENTS": "SANDBOX",
		"REVENUECAT_PRODUCT_PERIODS":       "cc_pro_monthly=monthly",
		"REVENUECAT_ENTITLEMENT_ID":        "pro",
	})
	secrets := secretValues(map[string]string{
		"SUBSCRIPTIONS_DATABASE_URL": dbURL,
		"REVENUECAT_API_KEY":         "api-key-fixture",
	})

	got, err := config.LoadWorkerSubscriptions(context.Background(), lookupFrom(env), secrets)
	require.NoError(t, err)
	require.True(t, got.Enabled)
	require.True(t, got.WebhookAuth.IsZero())
	require.True(t, got.SigningSecret.IsZero())
}

func mergeEnv(a, b map[string]string) map[string]string {
	merged := make(map[string]string, len(a)+len(b))
	for key, value := range a {
		merged[key] = value
	}
	for key, value := range b {
		merged[key] = value
	}
	return merged
}

type secretValues map[string]string

func (s secretValues) Secret(_ context.Context, name string) (config.Secret, error) {
	value, ok := s[name]
	if !ok {
		return config.Secret{}, config.ErrSecretNotFound
	}
	return config.NewSecret(value), nil
}

func fullSubscriptionSecrets() config.SecretSource {
	return secretValues(map[string]string{
		"SUBSCRIPTIONS_DATABASE_URL":        dbURL,
		"REVENUECAT_API_KEY":                "api-key-fixture",
		"REVENUECAT_WEBHOOK_AUTH":           webhookAuthFixture,
		"REVENUECAT_WEBHOOK_SIGNING_SECRET": "signing-secret-fixture",
	})
}

func missingSubscriptionSecrets() config.SecretSource { return secretValues{} }
