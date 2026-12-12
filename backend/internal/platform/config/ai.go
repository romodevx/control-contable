package config

import (
	"context"
	"errors"
	"fmt"
	"time"
)

const (
	secretAnthropicAPIKey    = "ANTHROPIC_API_KEY" //nolint:gosec // environment variable name, not credential material.
	keyAIExtractModel        = "AI_EXTRACT_MODEL"
	keyAIEscalationModel     = "AI_ESCALATION_MODEL"
	keyAIRequestTimeout      = "AI_REQUEST_TIMEOUT"
	keyAIMaxRetries          = "AI_MAX_RETRIES"
	defaultAIExtractModel    = "claude-haiku-5-5"
	defaultAIEscalationModel = "claude-sonnet-5-5"
	defaultAIRequestTimeout  = 20 * time.Second
	defaultAIMaxRetries      = 1
)

// AI contains provider configuration. APIKey is redacted by Secret formatting.
type AI struct {
	APIKey          Secret
	ExtractModel    string
	EscalationModel string
	RequestTimeout  time.Duration
	MaxRetries      int
}

// LoadAI reads optional Anthropic credentials and validates AI request settings.
// A missing key is allowed so the API can run with AI unavailable.
func LoadAI(ctx context.Context, lookup Lookup, secrets SecretSource) (AI, error) {
	cfg := AI{ExtractModel: valueOr(lookup, keyAIExtractModel, defaultAIExtractModel), EscalationModel: valueOr(lookup, keyAIEscalationModel, defaultAIEscalationModel)}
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
