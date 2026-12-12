package config

import (
	"context"
	"errors"
	"fmt"
	"time"
)

const (
	// maxAIQuotaLimit bounds configurable quota counters to a practical range.
	maxAIQuotaLimit           = 1_000_000
	secretAnthropicAPIKey     = "ANTHROPIC_API_KEY" //nolint:gosec // environment variable name, not credential material.
	keyAIExtractModel         = "AI_EXTRACT_MODEL"
	keyAIEscalationModel      = "AI_ESCALATION_MODEL"
	keyAIRequestTimeout       = "AI_REQUEST_TIMEOUT"
	keyAIMaxRetries           = "AI_MAX_RETRIES"
	keyAITrialScanLimit       = "AI_TRIAL_SCAN_LIMIT"
	keyAITrialAdviceLimit     = "AI_TRIAL_ADVICE_LIMIT"
	keyAIPaidScanLimit        = "AI_PAID_SCAN_LIMIT"
	keyAIPaidAdviceLimit      = "AI_PAID_ADVICE_LIMIT"
	defaultAIExtractModel     = "claude-haiku-5-5"
	defaultAIEscalationModel  = "claude-sonnet-5-5"
	defaultAIRequestTimeout   = 20 * time.Second
	defaultAIMaxRetries       = 1
	defaultAITrialScanLimit   = 10
	defaultAITrialAdviceLimit = 10
	defaultAIPaidScanLimit    = 300
	defaultAIPaidAdviceLimit  = 300
)

// AI contains provider configuration. APIKey is redacted by Secret formatting.
type AI struct {
	APIKey           Secret
	ExtractModel     string
	EscalationModel  string
	RequestTimeout   time.Duration
	MaxRetries       int
	TrialScanLimit   int
	TrialAdviceLimit int
	PaidScanLimit    int
	PaidAdviceLimit  int
}

// LoadAI reads optional Anthropic credentials and validates AI request settings.
// A missing key is allowed so the API can run with AI unavailable.
func LoadAI(ctx context.Context, lookup Lookup, secrets SecretSource) (AI, error) {
	cfg := AI{ExtractModel: valueOr(lookup, keyAIExtractModel, defaultAIExtractModel), EscalationModel: valueOr(lookup, keyAIEscalationModel, defaultAIEscalationModel)}
	limits := []struct {
		key      string
		fallback int
		target   *int
	}{
		{keyAITrialScanLimit, defaultAITrialScanLimit, &cfg.TrialScanLimit},
		{keyAITrialAdviceLimit, defaultAITrialAdviceLimit, &cfg.TrialAdviceLimit},
		{keyAIPaidScanLimit, defaultAIPaidScanLimit, &cfg.PaidScanLimit},
		{keyAIPaidAdviceLimit, defaultAIPaidAdviceLimit, &cfg.PaidAdviceLimit},
	}
	for _, limit := range limits {
		parsed, err := parseIntInRange(lookup, limit.key, limit.fallback, 1, maxAIQuotaLimit)
		if err != nil {
			return AI{}, err
		}
		*limit.target = parsed
	}
	rawTimeout := valueOr(lookup, keyAIRequestTimeout, defaultAIRequestTimeout.String())
	timeout, err := time.ParseDuration(rawTimeout)
	if err != nil || timeout <= 0 {
		return AI{}, fmt.Errorf("%s %q is not a positive duration", keyAIRequestTimeout, rawTimeout)
	}
	cfg.RequestTimeout = timeout
	rawRetries := valueOr(lookup, keyAIMaxRetries, fmt.Sprint(defaultAIMaxRetries))
	retries, err := parseIntInRange(func(key string) (string, bool) {
		if key == keyAIMaxRetries {
			return rawRetries, true
		}
		return "", false
	}, keyAIMaxRetries, defaultAIMaxRetries, 0, 5)
	if err != nil {
		return AI{}, err
	}
	cfg.MaxRetries = retries
	if key, ok := lookup(secretAnthropicAPIKey); ok && key != "" {
		if secrets == nil {
			return AI{}, errors.New("ANTHROPIC_API_KEY secret source unavailable")
		}
		cfg.APIKey, err = secrets.Secret(ctx, secretAnthropicAPIKey)
		if err != nil {
			return AI{}, fmt.Errorf("secret %s: %w", secretAnthropicAPIKey, err)
		}
	}
	return cfg, nil
}
