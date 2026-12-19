package main

import (
	"context"
	"crypto/rand"
	"database/sql"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/romodevx/control-contable/backend/adapter/http/router"
	subscriptionscore "github.com/romodevx/control-contable/backend/cmd/internal/subscriptions"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
	subscriptionshttp "github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http/webhookauth"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

// webhookOperation is the RevenueCat webhook's operationId.
const webhookOperation = "receiveRevenueCatWebhook"

// webhookStatementTimeout bounds every statement on the cc_webhook pool (ADR-0019 D3:
// the per-user write transaction is short and does no network I/O).
const webhookStatementTimeout = 2 * time.Second

// webhookHandler is module_subscriptions' webhook (M7-3.3).
type webhookHandler = subscriptionshttp.WebhookHandler

// subscriptionsModule is what the router needs from module_subscriptions. Its zero
// value is the unconfigured module: the webhook is answered as not built (404).
type subscriptionsModule struct {
	webhook         *webhookHandler
	authn           router.Authenticator
	operationLimits map[string]router.Limiter
}

// configured reports whether the webhook is served.
func (m subscriptionsModule) configured() bool { return m.webhook != nil && m.authn != nil }

// notBuilt lists the module's operations the router answers with the hidden 404.
func (m subscriptionsModule) notBuilt() []string {
	if m.configured() {
		return nil
	}
	return []string{webhookOperation}
}

// handler is the embedded webhook handler; unconfigured, it refuses (never reached
// behind the not-built 404).
func (m subscriptionsModule) handler() *webhookHandler {
	if m.webhook != nil {
		return m.webhook
	}
	return subscriptionshttp.NewWebhookHandler(unconfiguredIngestor{})
}

type unconfiguredIngestor struct{}

func (unconfiguredIngestor) IngestEvent(context.Context, usecase.EventInput, [32]byte) (usecase.IngestResult, error) {
	return usecase.IngestResult{}, usecase.ErrInboxUnavailable
}

// subscriptionsWiring is what module_subscriptions needs from the composition root.
type subscriptionsWiring struct {
	env    config.Environment
	cfg    config.Subscriptions
	pepper config.Secret // PUSH_TOKEN_INDEX_PEPPER: keys the user hash
	// webhookPool is cc_webhook (openSubscriptionsPool); appPool is cc_app, which
	// spends the shared RevenueCat budget.
	webhookPool *sql.DB
	appPool     *sql.DB
	limits      *ratelimitpg.Store
	logger      *slog.Logger
	now         func() time.Time
}

// openSubscriptionsPool opens the cc_webhook pool with the 2 s statement timeout and
// checks its role (login and session user). nil when the module is not configured.
func openSubscriptionsPool(ctx context.Context, cfg config.Subscriptions) (*sql.DB, error) {
	if !cfg.Enabled || cfg.DatabaseURL.IsZero() {
		return nil, nil
	}
	pool, err := pgdb.Open(cfg.DatabaseURL.Reveal(), pgdb.WithStatementTimeout(webhookStatementTimeout))
	if err != nil {
		return nil, fmt.Errorf("open subscriptions database: %w", err)
	}
	checkCtx, cancel := context.WithTimeout(ctx, roleCheckTimeout)
	defer cancel()
	if err := pgdb.CheckRuntimeRoleAs(checkCtx, pool, "cc_webhook"); err != nil {
		_ = pool.Close()
		return nil, fmt.Errorf("refusing to start: subscriptions database role: %w", err)
	}
	return pool, nil
}

// newSubscriptionsModule wires the webhook: authenticator (bearer + HMAC, D5), the
// RevenueCat client for the configured mode over the shared budget (W2), the
// cc_webhook stores and the ingestion use case.
func newSubscriptionsModule(w subscriptionsWiring) (subscriptionsModule, error) {
	if !w.cfg.Enabled || w.webhookPool == nil {
		return subscriptionsModule{}, nil
	}
	if w.appPool == nil || w.limits == nil || w.now == nil {
		return subscriptionsModule{}, errors.New("api: subscriptions need the cc_app pool, the client limiter and a clock")
	}
	authn, err := newWebhookAuthenticator(w)
	if err != nil {
		return subscriptionsModule{}, err
	}
	ingestor, err := newIngestor(w)
	if err != nil {
		return subscriptionsModule{}, err
	}
	return newWebhookModule(authn, ingestor, w.limits), nil
}

// newWebhookModule assembles the router-facing pieces (tests use it with stubs).
func newWebhookModule(authn router.Authenticator, ingestor subscriptionshttp.Ingestor, limits *ratelimitpg.Store) subscriptionsModule {
	operationLimits := make(map[string]router.Limiter, len(subscriptionshttp.ClientLimits))
	for op, policy := range subscriptionshttp.ClientLimits {
		if limits != nil { // nil only in handler unit tests without a database
			operationLimits[op] = limits.Bucket(policy)
		}
	}
	return subscriptionsModule{
		webhook: subscriptionshttp.NewWebhookHandler(ingestor), authn: authn, operationLimits: operationLimits,
	}
}

func newWebhookAuthenticator(w subscriptionsWiring) (*webhookauth.Authenticator, error) {
	bearer := w.cfg.WebhookAuth.RevealBytes()
	if len(bearer) == 0 {
		// Fake mode without REVENUECAT_WEBHOOK_AUTH (dev only, config enforces it):
		// an unknowable bearer, so every webhook is refused rather than open.
		bearer = []byte(rand.Text())
		w.logger.Warn("subscriptions_webhook_unauthenticatable", slog.String("reason", "no webhook bearer in fake mode"))
	}
	return webhookauth.New(webhookauth.Config{
		Bearer: bearer, PreviousBearer: w.cfg.PreviousWebhookAuth.RevealBytes(),
		SigningSecret: w.cfg.SigningSecret.RevealBytes(), RequireSignature: requireSignature(w.env, w.cfg.SigningSecret),
		MaxBodyBytes: subscriptionshttp.WebhookBodyLimit, Now: w.now, Logger: w.logger,
	})
}

// requireSignature: the HMAC is required in every environment but dev (ADR-0019 D5;
// config refuses a missing signing secret there), and in dev too once a signing
// secret is configured, so the local stack can exercise the production check.
func requireSignature(env config.Environment, signingSecret config.Secret) bool {
	return env != config.EnvDev || !signingSecret.IsZero()
}

func newIngestor(w subscriptionsWiring) (*usecase.Ingestor, error) {
	units, err := pgdb.NewTxManager(w.webhookPool)
	if err != nil {
		return nil, err
	}
	core, err := subscriptionscore.New(subscriptionscore.Deps{
		Env: w.env, Cfg: w.cfg, Pepper: w.pepper, BudgetPool: w.appPool, Units: units, Now: w.now, Logger: w.logger,
	})
	if err != nil {
		return nil, fmt.Errorf("api: %w", err)
	}
	return core.Ingestor, nil
}
