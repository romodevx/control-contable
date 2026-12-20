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
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/access/accessgorm"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
	subscriptionshttp "github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http/webhookauth"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

// webhookOperation is the RevenueCat webhook's operationId.
const webhookOperation = "receiveRevenueCatWebhook"

// webhookHandler is module_subscriptions' webhook (M7-3.3); subscriptionStatusHandler
// its app-facing getSubscription and syncSubscription (M7-4.1, M7-4.2).
type (
	webhookHandler            = subscriptionshttp.WebhookHandler
	subscriptionStatusHandler = subscriptionshttp.StatusHandler
)

// subscriptionOperations are the module's operationIds; unconfigured, the router
// answers all of them as not built (404).
var subscriptionOperations = []string{webhookOperation, "getSubscription", "syncSubscription"}

// subscriptionsModule is what the router needs from module_subscriptions. Its zero
// value is the unconfigured module: every operation is answered as not built (404).
type subscriptionsModule struct {
	webhook         *webhookHandler
	status          *subscriptionStatusHandler
	authn           router.Authenticator
	operationLimits map[string]router.Limiter
	userLimits      map[string]router.Limiter
}

// configured reports whether the module's operations are served.
func (m subscriptionsModule) configured() bool {
	return m.webhook != nil && m.status != nil && m.authn != nil
}

// notBuilt lists the module's operations the router answers with the hidden 404.
func (m subscriptionsModule) notBuilt() []string {
	if m.configured() {
		return nil
	}
	return subscriptionOperations
}

// handler is the embedded webhook handler; unconfigured, it refuses (never reached
// behind the not-built 404).
func (m subscriptionsModule) handler() *webhookHandler {
	if m.webhook != nil {
		return m.webhook
	}
	return subscriptionshttp.NewWebhookHandler(unconfiguredIngestor{})
}

// statusHandler is the embedded status handler; unconfigured, it answers the hidden
// 404 (never reached behind the not-built 404).
func (m subscriptionsModule) statusHandler() *subscriptionStatusHandler {
	if m.status != nil {
		return m.status
	}
	return subscriptionshttp.NewStatusHandler(unconfiguredStatus{}, unconfiguredStatus{})
}

type unconfiguredIngestor struct{}

func (unconfiguredIngestor) IngestEvent(context.Context, usecase.EventInput, [32]byte) (usecase.IngestResult, error) {
	return usecase.IngestResult{}, usecase.ErrInboxUnavailable
}

type unconfiguredStatus struct{}

func (unconfiguredStatus) Get(context.Context, domain.UserID) (usecase.Status, error) {
	return usecase.Status{}, errNotBuilt
}

func (unconfiguredStatus) Sync(context.Context, domain.UserID, string) (usecase.Status, error) {
	return usecase.Status{}, errNotBuilt
}

// subscriptionsWiring is what module_subscriptions needs from the composition root.
type subscriptionsWiring struct {
	env    config.Environment
	cfg    config.Subscriptions
	pepper config.Secret // PUSH_TOKEN_INDEX_PEPPER: keys the user hash
	// webhookPool is cc_webhook (openSubscriptionsPool); appPool is cc_app, which
	// spends the shared RevenueCat budget; appTx is the shared cc_app unit of work
	// the status read and its access policy run in.
	webhookPool *sql.DB
	appPool     *sql.DB
	appTx       *pgdb.TxManager
	limits      *ratelimitpg.Store
	logger      *slog.Logger
	now         func() time.Time
}

// newSubscriptionsModule wires the module: the webhook authenticator (bearer + HMAC,
// D5), the write path (RevenueCat client for the configured mode over the shared
// budget, W2; cc_webhook stores), the ingestion use case, and the status / sync use
// cases over the shared cc_app unit of work.
func newSubscriptionsModule(w subscriptionsWiring) (subscriptionsModule, error) {
	if !w.cfg.Enabled || w.webhookPool == nil {
		return subscriptionsModule{}, nil
	}
	if w.appPool == nil || w.appTx == nil || w.limits == nil || w.now == nil {
		return subscriptionsModule{}, errors.New("api: subscriptions need the cc_app pool and unit of work, the limiter and a clock")
	}
	authn, err := newWebhookAuthenticator(w)
	if err != nil {
		return subscriptionsModule{}, err
	}
	core, units, err := newSubscriptionsCore(w)
	if err != nil {
		return subscriptionsModule{}, err
	}
	reader, err := usecase.NewStatusReader(w.appTx, store.NewMirrors(),
		access.NewPolicy(w.appTx, accessgorm.NewStore(), accessgorm.NewStore(), clock.NewSystem()))
	if err != nil {
		return subscriptionsModule{}, fmt.Errorf("api: %w", err)
	}
	sync, err := usecase.NewSubscriptionSync(usecase.SubscriptionSyncDeps{
		Syncer: core.Syncer, Units: units, Keys: store.NewSyncKeys(), Status: reader,
		Hasher: core.Hasher, Now: w.now, Logger: w.logger,
	})
	if err != nil {
		return subscriptionsModule{}, fmt.Errorf("api: %w", err)
	}
	return newWebhookModule(authn, core.Ingestor, subscriptionshttp.NewStatusHandler(reader, sync), w.limits), nil
}

// newWebhookModule assembles the router-facing pieces (tests use it with stubs).
func newWebhookModule(authn router.Authenticator, ingestor subscriptionshttp.Ingestor, status *subscriptionStatusHandler, limits *ratelimitpg.Store) subscriptionsModule {
	operationLimits := make(map[string]router.Limiter, len(subscriptionshttp.ClientLimits))
	userLimits := make(map[string]router.Limiter, len(subscriptionshttp.UserLimits))
	if limits != nil { // nil only in handler unit tests without a database
		for op, policy := range subscriptionshttp.ClientLimits {
			operationLimits[op] = limits.Bucket(policy)
		}
		for op, policy := range subscriptionshttp.UserLimits {
			userLimits[op] = limits.Bucket(policy)
		}
	}
	return subscriptionsModule{
		webhook: subscriptionshttp.NewWebhookHandler(ingestor), status: status, authn: authn,
		operationLimits: operationLimits, userLimits: userLimits,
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

// newSubscriptionsCore wires the write path over the module's own cc_webhook unit of
// work, which it also returns for the sync key store.
func newSubscriptionsCore(w subscriptionsWiring) (subscriptionscore.Core, *pgdb.TxManager, error) {
	units, err := pgdb.NewTxManager(w.webhookPool)
	if err != nil {
		return subscriptionscore.Core{}, nil, err
	}
	core, err := subscriptionscore.New(subscriptionscore.Deps{
		Env: w.env, Cfg: w.cfg, Pepper: w.pepper, BudgetPool: w.appPool, Units: units, Now: w.now, Logger: w.logger,
	})
	if err != nil {
		return subscriptionscore.Core{}, nil, fmt.Errorf("api: %w", err)
	}
	return core, units, nil
}
