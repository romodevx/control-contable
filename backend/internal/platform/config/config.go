// Package config loads the process configuration from environment variables
// and secrets from a SecretSource port, validating everything up front and
// reporting every problem at once.
//
// Variables: APP_ENV (required: dev, staging, production), PORT (default
// 8080, as set by Cloud Run), LOG_LEVEL (debug, info, warn, error; default
// info), RATE_LIMIT_RPS and RATE_LIMIT_BURST (per-client-IP token bucket;
// default 10 and 20), TRUSTED_PROXY_HOPS (reverse proxies in front of the
// server that append to X-Forwarded-For; 0 trusts only the TCP peer address;
// defaults to 0 in dev and is required in staging and production),
// REQUEST_TIMEOUT (per-request deadline as a Go duration, 1s to 25s, under the
// server's 30 s WriteTimeout; default 10s). Secrets: DATABASE_URL. The auth
// module's keys load separately (LoadAuth).
//
// cmd/worker loads WorkerConfig instead (LoadWorker): APP_ENV, LOG_LEVEL and
// DATABASE_URL only, since it serves no HTTP.
package config

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"strconv"
	"time"
)

// Lookup reads one environment variable; os.LookupEnv in production.
type Lookup func(key string) (string, bool)

// Environment is the deployment environment.
type Environment string

// The deployment environments.
const (
	EnvDev        Environment = "dev"
	EnvStaging    Environment = "staging"
	EnvProduction Environment = "production"
)

var environments = []Environment{EnvDev, EnvStaging, EnvProduction}

// Variable and secret names.
const (
	keyAppEnv                   = "APP_ENV"
	keyPort                     = "PORT"
	keyLogLevel                 = "LOG_LEVEL"
	keyRateRPS                  = "RATE_LIMIT_RPS"
	keyRateBurst                = "RATE_LIMIT_BURST"
	keyProxyHops                = "TRUSTED_PROXY_HOPS"
	keyReqTimeout               = "REQUEST_TIMEOUT"
	secretDatabase              = "DATABASE_URL"
	secretSubscriptionsDatabase = "SUBSCRIPTIONS_DATABASE_URL"
)

const (
	defaultPort = "8080"
	minPort     = 1
	maxPort     = 65535

	defaultRateRPS   = 10
	defaultRateBurst = 20
	maxRate          = 10000 // bounds both RPS and burst

	defaultProxyHops = 0
	maxProxyHops     = 10
	httpWriteTimeout = 30 * time.Second

	// The per-request deadline (P0-29 FU1) stays below cmd/api's 30 s
	// WriteTimeout, so the 500 it produces still reaches the client.
	defaultRequestTimeout = 10 * time.Second
	minRequestTimeout     = time.Second
	maxRequestTimeout     = 25 * time.Second
)

// RateLimit configures the per-client token bucket: PerSecond tokens are
// refilled each second, up to Burst.
type RateLimit struct {
	PerSecond int
	Burst     int
}

// Config is the validated process configuration.
type Config struct {
	Env                      Environment
	HTTPAddr                 string // listen address, ":<PORT>"
	LogLevel                 slog.Level
	DatabaseURL              Secret
	SubscriptionsDatabaseURL Secret
	RateLimit                RateLimit
	// TrustedProxyHops is how many reverse proxies append to X-Forwarded-For
	// in front of the server; 0 trusts only the TCP peer address.
	TrustedProxyHops int
	// RequestTimeout is the deadline of every request's context.
	RequestTimeout time.Duration
	// AI contains validated provider, price, and quota settings.
	AI AI
}

// Load reads and validates the configuration. The error joins every problem
// found, and never contains a secret value.
func Load(ctx context.Context, lookup Lookup, secrets SecretSource) (Config, error) {
	var (
		cfg  Config
		errs []error
		err  error
	)
	if cfg.Env, err = parseEnvironment(lookup); err != nil {
		errs = append(errs, err)
	}
	if cfg.HTTPAddr, err = parseHTTPAddr(lookup); err != nil {
		errs = append(errs, err)
	}
	if cfg.LogLevel, err = parseLogLevel(lookup); err != nil {
		errs = append(errs, err)
	}
	if cfg.RateLimit.PerSecond, err = parseIntInRange(lookup, keyRateRPS, defaultRateRPS, 1, maxRate); err != nil {
		errs = append(errs, err)
	}
	if cfg.RateLimit.Burst, err = parseIntInRange(lookup, keyRateBurst, defaultRateBurst, 1, maxRate); err != nil {
		errs = append(errs, err)
	}
	if cfg.TrustedProxyHops, err = parseProxyHops(lookup, cfg.Env); err != nil {
		errs = append(errs, err)
	}
	if cfg.RequestTimeout, err = parseRequestTimeout(lookup); err != nil {
		errs = append(errs, err)
	}
	if cfg.DatabaseURL, err = secrets.Secret(ctx, secretDatabase); err != nil {
		errs = append(errs, fmt.Errorf("secret %s: %w", secretDatabase, err))
	} else if cfg.Env != "" {
		if err := RequireVerifiedDatabaseTLS(cfg.Env, secretDatabase, cfg.DatabaseURL); err != nil {
			errs = append(errs, err)
		}
	}
	if cfg.SubscriptionsDatabaseURL, err = optionalDatabaseSecret(lookup, cfg.Env, secretSubscriptionsDatabase); err != nil {
		errs = append(errs, err)
	}
	if cfg.AI, err = LoadAI(ctx, lookup, secrets); err != nil {
		errs = append(errs, err)
	}
	if len(errs) > 0 {
		return Config{}, fmt.Errorf("config: %w", errors.Join(errs...))
	}
	return cfg, nil
}

func optionalDatabaseSecret(lookup Lookup, env Environment, name string) (Secret, error) {
	raw, ok := lookup(name)
	if !ok || raw == "" {
		return Secret{}, nil
	}
	secret := NewSecret(raw)
	if err := RequireVerifiedDatabaseTLS(env, name, secret); err != nil {
		return Secret{}, err
	}
	return secret, nil
}

// ParseEnvironment reads and validates APP_ENV, for binaries that do not load a full
// Config (cmd/migrate).
func ParseEnvironment(lookup Lookup) (Environment, error) { return parseEnvironment(lookup) }

func parseEnvironment(lookup Lookup) (Environment, error) {
	raw, ok := lookup(keyAppEnv)
	if !ok || raw == "" {
		return "", fmt.Errorf("%s is required", keyAppEnv)
	}
	env := Environment(raw)
	if !slices.Contains(environments, env) {
		return "", fmt.Errorf("%s %q is not one of dev, staging, production", keyAppEnv, raw)
	}
	return env, nil
}

func parseHTTPAddr(lookup Lookup) (string, error) {
	port := valueOr(lookup, keyPort, defaultPort)
	n, err := strconv.Atoi(port)
	if err != nil || n < minPort || n > maxPort {
		return "", fmt.Errorf("%s %q is not a TCP port", keyPort, port)
	}
	return ":" + port, nil
}

func parseLogLevel(lookup Lookup) (slog.Level, error) {
	var level slog.Level
	raw := valueOr(lookup, keyLogLevel, slog.LevelInfo.String())
	if err := level.UnmarshalText([]byte(raw)); err != nil {
		return 0, fmt.Errorf("%s %q: %w", keyLogLevel, raw, err)
	}
	return level, nil
}

// parseProxyHops requires TRUSTED_PROXY_HOPS outside dev: behind a load
// balancer every request shares the proxy's peer address, so the dev default
// of 0 would put every client in one rate-limit bucket.
func parseProxyHops(lookup Lookup, env Environment) (int, error) {
	if v, ok := lookup(keyProxyHops); (!ok || v == "") && env != EnvDev && env != "" {
		return 0, fmt.Errorf("%s is required when %s is %s", keyProxyHops, keyAppEnv, env)
	}
	return parseIntInRange(lookup, keyProxyHops, defaultProxyHops, 0, maxProxyHops)
}

func parseRequestTimeout(lookup Lookup) (time.Duration, error) {
	raw := valueOr(lookup, keyReqTimeout, defaultRequestTimeout.String())
	d, err := time.ParseDuration(raw)
	if err != nil || d < minRequestTimeout || d > maxRequestTimeout {
		return 0, fmt.Errorf("%s %q is not a duration in [%s, %s]", keyReqTimeout, raw, minRequestTimeout, maxRequestTimeout)
	}
	return d, nil
}

func parseIntInRange(lookup Lookup, key string, fallback, minValue, maxValue int) (int, error) {
	raw := valueOr(lookup, key, strconv.Itoa(fallback))
	n, err := strconv.Atoi(raw)
	if err != nil || n < minValue || n > maxValue {
		return 0, fmt.Errorf("%s %q is not an integer in [%d, %d]", key, raw, minValue, maxValue)
	}
	return n, nil
}

func parseInt64InRange(lookup Lookup, key string, fallback, minValue, maxValue int64) (int64, error) {
	raw := valueOr(lookup, key, strconv.FormatInt(fallback, 10))
	n, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || n < minValue || n > maxValue {
		return 0, fmt.Errorf("%s %q is not an integer in [%d, %d]", key, raw, minValue, maxValue)
	}
	return n, nil
}

func valueOr(lookup Lookup, key, fallback string) string {
	if v, ok := lookup(key); ok && v != "" {
		return v
	}
	return fallback
}
