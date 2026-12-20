package config

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/url"
	"strconv"
	"strings"
	"time"
)

const (
	// maxAIQuotaLimit bounds configurable quota counters to a practical range.
	maxAIQuotaLimit                 = 1_000_000
	maxAICostCapMicroUSD            = int64(1_000_000_000_000)
	maxAICircuitFailureThreshold    = 1_000_000
	secretAnthropicAPIKey           = "ANTHROPIC_API_KEY" //nolint:gosec // environment variable name, not credential material.
	keyAIExtractModel               = "AI_EXTRACT_MODEL"
	keyAIEscalationModel            = "AI_ESCALATION_MODEL"
	keyAIRequestTimeout             = "AI_REQUEST_TIMEOUT"
	keyAIExtractRequestTimeout      = "AI_EXTRACT_REQUEST_TIMEOUT"
	keyAIMaxConcurrentDecodes       = "AI_MAX_CONCURRENT_DECODES"
	keyAIBaseURL                    = "AI_BASE_URL"
	keyAIProvider                   = "AI_PROVIDER"
	keyAIProviderRequired           = "AI_PROVIDER_REQUIRED"
	keyAIPrices                     = "AI_PRICES"
	keyAIConsentVersion             = "AI_CONSENT_VERSION"
	keyAIMaxRetries                 = "AI_MAX_RETRIES"
	keyAITrialScanLimit             = "AI_TRIAL_SCAN_LIMIT"
	keyAITrialAdviceLimit           = "AI_TRIAL_ADVICE_LIMIT"
	keyAIPaidScanLimit              = "AI_PAID_SCAN_LIMIT"
	keyAIPaidAdviceLimit            = "AI_PAID_ADVICE_LIMIT"
	keyAITrialDailyCallLimit        = "AI_TRIAL_DAILY_CALL_LIMIT"
	keyAIPaidDailyCallLimit         = "AI_PAID_DAILY_CALL_LIMIT"
	keyAIUserDailyCostCapMicroUSD   = "AI_USER_DAILY_COST_CAP_MICRO_USD"
	keyAIGlobalDailyCostCapMicroUSD = "AI_GLOBAL_DAILY_COST_CAP_MICRO_USD"
	keyAIMaxInflightPerUser         = "AI_MAX_INFLIGHT_PER_USER"
	keyAIPerMinuteCallLimit         = "AI_PER_MINUTE_CALL_LIMIT"
	keyAICircuitFailureThreshold    = "AI_CIRCUIT_FAILURE_THRESHOLD"
	keyAICircuitCooldown            = "AI_CIRCUIT_COOLDOWN"
	defaultAIExtractModel           = "claude-haiku-5-5"
	defaultAIEscalationModel        = "claude-sonnet-5-5"
	defaultAIRequestTimeout         = 20 * time.Second
	defaultAIExtractRequestTimeout  = 26 * time.Second
	// extractResponseHeadroom covers the extraction's post-call reads (their
	// own 3 s budget, usecase.postCallReadTimeout) plus writing the response,
	// so a billed call never outlives the server's WriteTimeout.
	extractResponseHeadroom             = 4 * time.Second
	defaultAIBaseURL                    = "https://api.anthropic.com"
	defaultAIConsentVersion             = "2026-12-v2"
	defaultAIMaxRetries                 = 1
	defaultAITrialScanLimit             = 10
	defaultAITrialAdviceLimit           = 10
	defaultAIPaidScanLimit              = 300
	defaultAIPaidAdviceLimit            = 300
	defaultAITrialDailyCallLimit        = 30
	defaultAIPaidDailyCallLimit         = 100
	defaultAIUserDailyCostCapMicroUSD   = int64(500_000)
	defaultAIGlobalDailyCostCapMicroUSD = int64(20_000_000)
	defaultAIMaxInflightPerUser         = 2
	defaultAIMaxConcurrentDecodes       = 2
	defaultAIPerMinuteCallLimit         = 6
	defaultAICircuitFailureThreshold    = 5
	defaultAICircuitCooldown            = time.Minute
)

// AI contains provider, quota, and price configuration. APIKey is redacted by Secret formatting.
type AI struct {
	// Required (AI_PROVIDER_REQUIRED) declares that the environment intends AI, so a
	// missing provider key is an ERROR even while module_aiassist is still OFF.
	Required                   bool
	Provider                   string
	APIKey                     Secret
	ConsentVersion             string
	BaseURL                    string
	Prices                     map[string]AIModelPrice
	ExtractModel               string
	EscalationModel            string
	RequestTimeout             time.Duration
	ExtractRequestTimeout      time.Duration
	MaxRetries                 int
	TrialScanLimit             int
	TrialAdviceLimit           int
	PaidScanLimit              int
	PaidAdviceLimit            int
	TrialDailyCallLimit        int
	PaidDailyCallLimit         int
	UserDailyCostCapMicroUSD   int64
	GlobalDailyCostCapMicroUSD int64
	MaxInflightPerUser         int
	MaxConcurrentDecodes       int
	PerMinuteCallLimit         int
	CircuitFailureThreshold    int
	CircuitCooldown            time.Duration
}

// AIModelPrice contains micro-USD per million-token prices for one model.
type AIModelPrice struct {
	Input      int64 `json:"input"`
	Output     int64 `json:"output"`
	CacheRead  int64 `json:"cache_read"`
	CacheWrite int64 `json:"cache_write"`
}

// DefaultAIPrices is the verified Anthropic price schedule used when AI_PRICES is omitted.
func DefaultAIPrices() map[string]AIModelPrice {
	return map[string]AIModelPrice{
		"claude-haiku-5-5":  {Input: 100_000, Output: 500_000, CacheRead: 10_000, CacheWrite: 125_000},
		"claude-sonnet-5-5": {Input: 2_000_000, Output: 10_000_000, CacheRead: 100_000, CacheWrite: 2_500_000},
	}
}

// LoadAI reads optional Anthropic credentials and validates AI request settings.
// A missing key is allowed so the API can run with AI unavailable.
func LoadAI(ctx context.Context, lookup Lookup, secrets SecretSource) (AI, error) {
	cfg := AI{
		Provider:        "anthropic",
		ExtractModel:    valueOr(lookup, keyAIExtractModel, defaultAIExtractModel),
		EscalationModel: valueOr(lookup, keyAIEscalationModel, defaultAIEscalationModel),
		BaseURL:         valueOr(lookup, keyAIBaseURL, defaultAIBaseURL),
		ConsentVersion:  valueOr(lookup, keyAIConsentVersion, defaultAIConsentVersion),
		Prices:          DefaultAIPrices(),
	}
	if provider, ok := lookup(keyAIProvider); ok {
		cfg.Provider = strings.TrimSpace(provider)
	}
	if raw, ok := lookup(keyAIProviderRequired); ok && strings.TrimSpace(raw) != "" {
		required, err := strconv.ParseBool(strings.TrimSpace(raw))
		if err != nil {
			return AI{}, fmt.Errorf("%s must be a boolean: %w", keyAIProviderRequired, err)
		}
		cfg.Required = required
	}
	if cfg.Provider != "anthropic" && cfg.Provider != "fake" {
		return AI{}, fmt.Errorf("%s must be anthropic or fake", keyAIProvider)
	}
	if cfg.Provider == "fake" && valueOr(lookup, keyAppEnv, "") != string(EnvDev) {
		return AI{}, fmt.Errorf("%s=fake is allowed only when APP_ENV=dev", keyAIProvider)
	}
	if version, ok := lookup(keyAIConsentVersion); ok {
		cfg.ConsentVersion = version
	}
	if strings.TrimSpace(cfg.ExtractModel) == "" || strings.TrimSpace(cfg.EscalationModel) == "" {
		return AI{}, errors.New("AI_EXTRACT_MODEL and AI_ESCALATION_MODEL must be non-empty")
	}
	if len(cfg.ConsentVersion) < 1 || len(cfg.ConsentVersion) > 32 || strings.TrimSpace(cfg.ConsentVersion) != cfg.ConsentVersion {
		return AI{}, fmt.Errorf("%s must contain 1 to 32 non-whitespace characters", keyAIConsentVersion)
	}
	baseURL, err := url.Parse(cfg.BaseURL)
	if err != nil || baseURL.Scheme != "https" || baseURL.Host == "" || baseURL.User != nil || baseURL.RawQuery != "" || baseURL.Fragment != "" {
		return AI{}, fmt.Errorf("%s %q must be an https URL", keyAIBaseURL, cfg.BaseURL)
	}
	if raw, ok := lookup(keyAIPrices); ok {
		prices := make(map[string]AIModelPrice)
		decoder := json.NewDecoder(strings.NewReader(raw))
		decoder.DisallowUnknownFields()
		if err := decoder.Decode(&prices); err != nil {
			return AI{}, fmt.Errorf("%s must be a JSON model price object: %w", keyAIPrices, err)
		}
		if err := decoder.Decode(new(any)); err != io.EOF {
			return AI{}, fmt.Errorf("%s must contain exactly one JSON object", keyAIPrices)
		}
		for model, price := range prices {
			if strings.TrimSpace(model) == "" || price.Input < 0 || price.Output < 0 || price.CacheRead < 0 || price.CacheWrite < 0 {
				return AI{}, fmt.Errorf("%s contains invalid price entry for model %q", keyAIPrices, model)
			}
		}
		cfg.Prices = prices
	}
	limits := []struct {
		key      string
		fallback int
		target   *int
	}{
		{keyAITrialScanLimit, defaultAITrialScanLimit, &cfg.TrialScanLimit},
		{keyAITrialAdviceLimit, defaultAITrialAdviceLimit, &cfg.TrialAdviceLimit},
		{keyAIPaidScanLimit, defaultAIPaidScanLimit, &cfg.PaidScanLimit},
		{keyAIPaidAdviceLimit, defaultAIPaidAdviceLimit, &cfg.PaidAdviceLimit},
		{keyAITrialDailyCallLimit, defaultAITrialDailyCallLimit, &cfg.TrialDailyCallLimit},
		{keyAIPaidDailyCallLimit, defaultAIPaidDailyCallLimit, &cfg.PaidDailyCallLimit},
		{keyAIMaxInflightPerUser, defaultAIMaxInflightPerUser, &cfg.MaxInflightPerUser},
		{keyAIPerMinuteCallLimit, defaultAIPerMinuteCallLimit, &cfg.PerMinuteCallLimit},
	}
	for _, limit := range limits {
		parsed, err := parseIntInRange(lookup, limit.key, limit.fallback, 1, maxAIQuotaLimit)
		if err != nil {
			return AI{}, err
		}
		*limit.target = parsed
	}
	if cfg.UserDailyCostCapMicroUSD, err = parseInt64InRange(lookup, keyAIUserDailyCostCapMicroUSD, defaultAIUserDailyCostCapMicroUSD, 1, maxAICostCapMicroUSD); err != nil {
		return AI{}, err
	}
	if cfg.GlobalDailyCostCapMicroUSD, err = parseInt64InRange(lookup, keyAIGlobalDailyCostCapMicroUSD, defaultAIGlobalDailyCostCapMicroUSD, 1, maxAICostCapMicroUSD); err != nil {
		return AI{}, err
	}
	if cfg.MaxConcurrentDecodes, err = parseIntInRange(lookup, keyAIMaxConcurrentDecodes, defaultAIMaxConcurrentDecodes, 1, 32); err != nil {
		return AI{}, err
	}
	if cfg.CircuitFailureThreshold, err = parseIntInRange(lookup, keyAICircuitFailureThreshold, defaultAICircuitFailureThreshold, 1, maxAICircuitFailureThreshold); err != nil {
		return AI{}, err
	}
	rawCooldown := valueOr(lookup, keyAICircuitCooldown, defaultAICircuitCooldown.String())
	if cfg.CircuitCooldown, err = time.ParseDuration(rawCooldown); err != nil || cfg.CircuitCooldown <= 0 {
		return AI{}, fmt.Errorf("%s %q is not a positive duration", keyAICircuitCooldown, rawCooldown)
	}
	rawTimeout := valueOr(lookup, keyAIRequestTimeout, defaultAIRequestTimeout.String())
	timeout, err := time.ParseDuration(rawTimeout)
	if err != nil || timeout <= 0 {
		return AI{}, fmt.Errorf("%s %q is not a positive duration", keyAIRequestTimeout, rawTimeout)
	}
	cfg.RequestTimeout = timeout
	rawExtractTimeout := valueOr(lookup, keyAIExtractRequestTimeout, defaultAIExtractRequestTimeout.String())
	extractTimeout, err := time.ParseDuration(rawExtractTimeout)
	if err != nil || extractTimeout <= 0 || extractTimeout+extractResponseHeadroom > httpWriteTimeout {
		return AI{}, fmt.Errorf("%s %q must be a positive duration of at most %s", keyAIExtractRequestTimeout, rawExtractTimeout, httpWriteTimeout-extractResponseHeadroom)
	}
	cfg.ExtractRequestTimeout = extractTimeout
	retries, err := parseIntInRange(lookup, keyAIMaxRetries, defaultAIMaxRetries, 0, 5)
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
