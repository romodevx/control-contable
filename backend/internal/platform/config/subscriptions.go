package config

import (
	"context"
	"crypto/subtle"
	"errors"
	"fmt"
	"slices"
	"strings"
)

const (
	keyRevenueCatMode                   = "REVENUECAT_MODE"
	keyRevenueCatProjectID              = "REVENUECAT_PROJECT_ID"
	keyRevenueCatAcceptedEnvironments   = "REVENUECAT_ACCEPTED_ENVIRONMENTS"
	keyRevenueCatProductPeriods         = "REVENUECAT_PRODUCT_PERIODS"
	keyRevenueCatEntitlementID          = "REVENUECAT_ENTITLEMENT_ID"
	keyRevenueCatSandboxAllowedUsers    = "REVENUECAT_SANDBOX_ALLOWED_USERS"
	keyRevenueCatFakeBaseURL            = "REVENUECAT_FAKE_BASE_URL"
	defaultRevenueCatFakeBaseURL        = "http://127.0.0.1:8081"
	secretSubscriptionsDatabase         = "SUBSCRIPTIONS_DATABASE_URL"
	secretRevenueCatAPIKey              = "REVENUECAT_API_KEY"                //nolint:gosec // environment variable name, not credential material.
	secretRevenueCatWebhookAuth         = "REVENUECAT_WEBHOOK_AUTH"           //nolint:gosec // secret identifier, not credential material.
	secretRevenueCatWebhookAuthPrevious = "REVENUECAT_WEBHOOK_AUTH_PREVIOUS"  //nolint:gosec // secret identifier, not credential material.
	secretRevenueCatSigningSecret       = "REVENUECAT_WEBHOOK_SIGNING_SECRET" //nolint:gosec // secret identifier, not credential material.
	defaultRevenueCatMode               = "live"
	developmentRevenueCatMode           = "fake"
)

// Subscriptions contains validated RevenueCat and webhook configuration. Enabled is false
// when no subscriptions settings or secrets are present, allowing the API and worker to boot
// while module_subscriptions is disabled.
type Subscriptions struct {
	Enabled              bool
	Mode                 string
	DatabaseURL          Secret
	APIKey               Secret
	WebhookAuth          Secret
	PreviousWebhookAuth  Secret
	SigningSecret        Secret
	ProjectID            string
	AcceptedEnvironments []string
	ProductPeriods       map[string]string
	EntitlementID        string
	SandboxAllowedUsers  []string
	// FakeBaseURL is the dev fake RevenueCat (D9); set in fake mode only, so a live
	// process never reads a base URL from the environment.
	FakeBaseURL string
}

// LoadSubscriptions reads and validates subscriptions settings. Live credentials are
// optional only when the module has no configuration at all; once configured, a partial
// setup fails closed outside development.
func LoadSubscriptions(ctx context.Context, lookup Lookup, secrets SecretSource) (Subscriptions, error) {
	return loadSubscriptions(ctx, lookup, secrets, true)
}

// LoadWorkerSubscriptions loads the shared RevenueCat read settings without requiring or
// exposing the API-only webhook bearer and signing secrets.
func LoadWorkerSubscriptions(ctx context.Context, lookup Lookup, secrets SecretSource) (Subscriptions, error) {
	return loadSubscriptions(ctx, lookup, secrets, false)
}

func loadSubscriptions(ctx context.Context, lookup Lookup, secrets SecretSource, requireWebhookSecrets bool) (Subscriptions, error) {
	mode := strings.TrimSpace(valueOr(lookup, keyRevenueCatMode, defaultRevenueCatMode))
	if mode != defaultRevenueCatMode && mode != developmentRevenueCatMode {
		return Subscriptions{}, fmt.Errorf("%s must be live or fake", keyRevenueCatMode)
	}
	if !hasSubscriptionsSettings(lookup) {
		return Subscriptions{}, nil
	}

	var cfg Subscriptions
	cfg.Mode = mode
	cfg.ProjectID = strings.TrimSpace(valueOr(lookup, keyRevenueCatProjectID, ""))
	cfg.EntitlementID = strings.TrimSpace(valueOr(lookup, keyRevenueCatEntitlementID, ""))
	cfg.AcceptedEnvironments = parseCSV(valueOr(lookup, keyRevenueCatAcceptedEnvironments, ""))
	cfg.SandboxAllowedUsers = parseCSV(valueOr(lookup, keyRevenueCatSandboxAllowedUsers, ""))

	var err error
	if raw, ok := lookup(keyRevenueCatProductPeriods); ok && strings.TrimSpace(raw) != "" {
		cfg.ProductPeriods, err = parseRevenueCatProductPeriods(raw)
		if err != nil {
			return Subscriptions{}, err
		}
	}

	secretNames := []string{secretSubscriptionsDatabase, secretRevenueCatAPIKey}
	if requireWebhookSecrets {
		secretNames = append(secretNames, secretRevenueCatWebhookAuth, secretRevenueCatWebhookAuthPrevious, secretRevenueCatSigningSecret)
	}
	secretValues := make(map[string]Secret, len(secretNames))
	presentSecret := false
	for _, name := range secretNames {
		value, secretErr := secrets.Secret(ctx, name)
		if secretErr == nil {
			secretValues[name] = value
			presentSecret = presentSecret || !value.IsZero()
			continue
		}
		if !errors.Is(secretErr, ErrSecretNotFound) {
			return Subscriptions{}, fmt.Errorf("secret %s: %w", name, secretErr)
		}
	}

	configured := presentSecret || cfg.ProjectID != "" || cfg.EntitlementID != "" ||
		len(cfg.AcceptedEnvironments) > 0 || len(cfg.ProductPeriods) > 0 ||
		len(cfg.SandboxAllowedUsers) > 0 || (lookupHasValue(lookup, keyRevenueCatMode) && mode != defaultRevenueCatMode)
	if !configured {
		return Subscriptions{}, nil
	}
	cfg.Enabled = true

	appEnv := Environment(valueOr(lookup, keyAppEnv, ""))
	if mode == developmentRevenueCatMode {
		if appEnv != EnvDev {
			return Subscriptions{}, fmt.Errorf("%s=fake is allowed only when APP_ENV=dev", keyRevenueCatMode)
		}
	}
	if len(cfg.AcceptedEnvironments) == 0 && appEnv == EnvDev {
		cfg.AcceptedEnvironments = []string{"SANDBOX"}
	}

	if cfg.ProjectID == "" {
		return Subscriptions{}, fmt.Errorf("%s is required when subscriptions are configured", keyRevenueCatProjectID)
	}
	if len(cfg.AcceptedEnvironments) == 0 {
		return Subscriptions{}, fmt.Errorf("%s is required when subscriptions are configured", keyRevenueCatAcceptedEnvironments)
	}
	if len(cfg.AcceptedEnvironments) > 0 {
		if err := validateRevenueCatEnvironments(appEnv, cfg.AcceptedEnvironments); err != nil {
			return Subscriptions{}, err
		}
	}
	if err := validateUserHashes(keyRevenueCatSandboxAllowedUsers, cfg.SandboxAllowedUsers); err != nil {
		return Subscriptions{}, err
	}
	if len(cfg.ProductPeriods) == 0 {
		return Subscriptions{}, fmt.Errorf("%s is required when subscriptions are configured", keyRevenueCatProductPeriods)
	}
	if cfg.EntitlementID == "" {
		return Subscriptions{}, fmt.Errorf("%s is required when subscriptions are configured", keyRevenueCatEntitlementID)
	}

	if mode == developmentRevenueCatMode {
		return fakeSubscriptions(lookup, cfg, secretValues, requireWebhookSecrets)
	}
	requiredSecrets := []string{secretSubscriptionsDatabase, secretRevenueCatAPIKey}
	if requireWebhookSecrets {
		requiredSecrets = append(requiredSecrets, secretRevenueCatWebhookAuth)
	}
	for _, name := range requiredSecrets {
		if secretValues[name].IsZero() {
			return Subscriptions{}, fmt.Errorf("secret %s is required when subscriptions are configured", name)
		}
	}
	if requireWebhookSecrets && appEnv != EnvDev && secretValues[secretRevenueCatSigningSecret].IsZero() {
		return Subscriptions{}, fmt.Errorf("secret %s is required outside dev", secretRevenueCatSigningSecret)
	}
	if requireWebhookSecrets && appEnv != EnvDev {
		if err := validateWebhookBearers(secretValues[secretRevenueCatWebhookAuth], secretValues[secretRevenueCatWebhookAuthPrevious]); err != nil {
			return Subscriptions{}, err
		}
	}
	cfg.DatabaseURL = secretValues[secretSubscriptionsDatabase]
	cfg.APIKey = secretValues[secretRevenueCatAPIKey]
	if requireWebhookSecrets {
		cfg.WebhookAuth = secretValues[secretRevenueCatWebhookAuth]
		cfg.PreviousWebhookAuth = secretValues[secretRevenueCatWebhookAuthPrevious]
		cfg.SigningSecret = secretValues[secretRevenueCatSigningSecret]
	}
	if appEnv != EnvDev {
		if err := RequireVerifiedDatabaseTLS(appEnv, secretSubscriptionsDatabase, cfg.DatabaseURL); err != nil {
			return Subscriptions{}, err
		}
	}
	return cfg, nil
}

// fakeSubscriptions completes a fake-mode (dev) configuration: the fake replaces
// RevenueCat, not the database, so the cc_webhook pool still opens. Webhook secrets
// are loaded when present; without a bearer the API refuses every webhook.
func fakeSubscriptions(lookup Lookup, cfg Subscriptions, secretValues map[string]Secret, webhook bool) (Subscriptions, error) {
	cfg.DatabaseURL = secretValues[secretSubscriptionsDatabase]
	if cfg.DatabaseURL.IsZero() {
		return Subscriptions{}, fmt.Errorf("secret %s is required when subscriptions are configured", secretSubscriptionsDatabase)
	}
	cfg.APIKey = secretValues[secretRevenueCatAPIKey]
	if webhook {
		cfg.WebhookAuth = secretValues[secretRevenueCatWebhookAuth]
		cfg.PreviousWebhookAuth = secretValues[secretRevenueCatWebhookAuthPrevious]
		cfg.SigningSecret = secretValues[secretRevenueCatSigningSecret]
	}
	cfg.FakeBaseURL = strings.TrimSpace(valueOr(lookup, keyRevenueCatFakeBaseURL, defaultRevenueCatFakeBaseURL))
	return cfg, nil
}

func hasSubscriptionsSettings(lookup Lookup) bool {
	for _, key := range []string{
		keyRevenueCatProjectID,
		keyRevenueCatAcceptedEnvironments,
		keyRevenueCatProductPeriods,
		keyRevenueCatEntitlementID,
		keyRevenueCatSandboxAllowedUsers,
	} {
		if lookupHasValue(lookup, key) {
			return true
		}
	}
	return lookupHasValue(lookup, keyRevenueCatMode) && valueOr(lookup, keyRevenueCatMode, "") == developmentRevenueCatMode
}

func lookupHasValue(lookup Lookup, key string) bool {
	value, ok := lookup(key)
	return ok && strings.TrimSpace(value) != ""
}

func parseCSV(raw string) []string {
	if strings.TrimSpace(raw) == "" {
		return nil
	}
	parts := strings.Split(raw, ",")
	values := make([]string, 0, len(parts))
	for _, part := range parts {
		values = append(values, strings.TrimSpace(part))
	}
	return values
}

func parseRevenueCatProductPeriods(raw string) (map[string]string, error) {
	products := make(map[string]string)
	for _, pair := range strings.Split(raw, ",") {
		product, period, ok := strings.Cut(strings.TrimSpace(pair), "=")
		product = strings.TrimSpace(product)
		period = strings.TrimSpace(period)
		if !ok || product == "" || len(product) > 100 || !slices.Contains([]string{"weekly", "monthly", "yearly"}, period) {
			return nil, fmt.Errorf("%s must be comma-separated product_id=weekly|monthly|yearly pairs", keyRevenueCatProductPeriods)
		}
		if _, exists := products[product]; exists {
			return nil, fmt.Errorf("%s contains duplicate product id %q", keyRevenueCatProductPeriods, product)
		}
		products[product] = period
	}
	return products, nil
}

func validateRevenueCatEnvironments(appEnv Environment, environments []string) error {
	seen := make(map[string]struct{}, len(environments))
	for _, environment := range environments {
		if environment != "SANDBOX" && environment != "PRODUCTION" {
			return fmt.Errorf("%s contains unknown environment %q", keyRevenueCatAcceptedEnvironments, environment)
		}
		if _, exists := seen[environment]; exists {
			return fmt.Errorf("%s contains duplicate environment %q", keyRevenueCatAcceptedEnvironments, environment)
		}
		seen[environment] = struct{}{}
	}
	want := map[Environment][]string{
		EnvDev:        {"SANDBOX"},
		EnvStaging:    {"SANDBOX"},
		EnvProduction: {"SANDBOX", "PRODUCTION"},
	}[appEnv]
	if len(want) != len(seen) {
		return fmt.Errorf("%s is invalid for APP_ENV=%s", keyRevenueCatAcceptedEnvironments, appEnv)
	}
	for _, value := range want {
		if _, ok := seen[value]; !ok {
			return fmt.Errorf("%s is invalid for APP_ENV=%s", keyRevenueCatAcceptedEnvironments, appEnv)
		}
	}
	return nil
}

// minWebhookBearerBytes is the shortest webhook bearer accepted outside dev
// (security review M7-3 L3): 256 bits.
const minWebhookBearerBytes = 32

// validateWebhookBearers requires strong, distinct current and previous bearers.
func validateWebhookBearers(current, previous Secret) error {
	if len(current.RevealBytes()) < minWebhookBearerBytes {
		return fmt.Errorf("secret %s must be at least %d bytes", secretRevenueCatWebhookAuth, minWebhookBearerBytes)
	}
	if previous.IsZero() {
		return nil
	}
	if len(previous.RevealBytes()) < minWebhookBearerBytes {
		return fmt.Errorf("secret %s must be at least %d bytes", secretRevenueCatWebhookAuthPrevious, minWebhookBearerBytes)
	}
	if subtle.ConstantTimeCompare(current.RevealBytes(), previous.RevealBytes()) == 1 {
		return fmt.Errorf("secret %s must differ from %s", secretRevenueCatWebhookAuthPrevious, secretRevenueCatWebhookAuth)
	}
	return nil
}

// userHashLength is the userhash format: 32 lowercase hex characters (128 bits).
const userHashLength = 32

// validateUserHashes requires every entry to be a user hash, unique: a pasted user
// id or a typo would otherwise be accepted and never match (fails closed, silently).
func validateUserHashes(key string, values []string) error {
	for _, value := range values {
		if len(value) != userHashLength || strings.Trim(value, "0123456789abcdef") != "" {
			return fmt.Errorf("%s entries must be %d lowercase hex characters (a user hash)", key, userHashLength)
		}
	}
	return validateRevenueCatIDs(key, values)
}

func validateRevenueCatIDs(key string, values []string) error {
	seen := make(map[string]struct{}, len(values))
	for _, value := range values {
		if value == "" || len(value) > 128 {
			return fmt.Errorf("%s entries must contain 1 to 128 characters", key)
		}
		if _, exists := seen[value]; exists {
			return fmt.Errorf("%s contains duplicate entry", key)
		}
		seen[value] = struct{}{}
	}
	return nil
}
