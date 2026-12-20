// Package subscriptions wires module_subscriptions' write path the same way in the
// API and the worker: the RevenueCat client for the configured mode over the shared
// budget (ADR-0019 D8, security review M7-2 W2), the keyed user hash, the cc_webhook
// stores, SyncUser and the ingestion use case.
package subscriptions

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log/slog"
	mathrand "math/rand/v2"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/rcv2"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/userhash"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

const (
	// StatementTimeout bounds every statement on the cc_webhook pool (ADR-0019 D3: a
	// locked per-user transaction never waits longer), in the API and the worker.
	StatementTimeout = 2 * time.Second
	// roleCheckTimeout bounds the boot-time role check.
	roleCheckTimeout = 10 * time.Second
)

// OpenPool opens the cc_webhook pool with StatementTimeout and refuses any login
// but cc_webhook (current_user and session_user). It returns nil, nil while the
// module is not configured.
func OpenPool(ctx context.Context, cfg config.Subscriptions) (*sql.DB, error) {
	if !cfg.Enabled || cfg.DatabaseURL.IsZero() {
		return nil, nil
	}
	pool, err := pgdb.Open(cfg.DatabaseURL.Reveal(), pgdb.WithStatementTimeout(StatementTimeout))
	if err != nil {
		return nil, fmt.Errorf("open subscriptions database: %w", err)
	}
	checkCtx, cancel := context.WithTimeout(ctx, roleCheckTimeout)
	defer cancel()
	if err := pgdb.CheckRuntimeRoleAs(checkCtx, pool, "cc_webhook"); err != nil {
		return nil, errors.Join(fmt.Errorf("refusing to start: subscriptions database role: %w", err), pool.Close())
	}
	return pool, nil
}

// Deps are what the core needs from a composition root.
type Deps struct {
	Env config.Environment
	Cfg config.Subscriptions
	// Pepper is PUSH_TOKEN_INDEX_PEPPER: it keys the user hash.
	Pepper config.Secret
	// BudgetPool spends the shared RevenueCat budget: cc_app in the API, cc_worker in
	// the worker (each role's grants admit its own shares).
	BudgetPool *sql.DB
	// Units is the cc_webhook unit of work (ReadWrite per user, System for the
	// directory and the inbox).
	Units  CombinedManager
	Now    func() time.Time
	Logger *slog.Logger
}

// CombinedManager is a manager of both kinds (*pgdb.TxManager).
type CombinedManager interface {
	tx.Manager
	tx.SystemManager
}

// Core is the wired write path.
type Core struct {
	Syncer   *usecase.Syncer
	Ingestor *usecase.Ingestor
	Hasher   userhash.Hasher
}

// New wires the core.
func New(d Deps) (Core, error) {
	if d.BudgetPool == nil || d.Units == nil || d.Now == nil {
		return Core{}, errors.New("subscriptions: the budget pool, the cc_webhook units and a clock are required")
	}
	budgetStore, err := rcv2.NewBudgetStore(d.BudgetPool, d.Now)
	if err != nil {
		return Core{}, err
	}
	client, err := rcv2.NewForMode(rcv2.ModeConfig{
		Mode: d.Cfg.Mode, AppEnv: string(d.Env), FakeBaseURL: d.Cfg.FakeBaseURL,
		APIKey: d.Cfg.APIKey.Reveal(), ProjectID: d.Cfg.ProjectID,
	}, rcv2.NewSharedBudget(budgetStore).WithLogger(d.Logger))
	if err != nil {
		return Core{}, fmt.Errorf("subscriptions: revenuecat client: %w", err)
	}
	client.WithLogger(d.Logger)
	hasher, err := NewUserHasher(d.Env, d.Pepper)
	if err != nil {
		return Core{}, err
	}
	syncer, err := usecase.NewSyncer(usecase.SyncDeps{
		Source: client, Units: d.Units, System: d.Units, Directory: store.NewDirectory(), State: store.NewState(),
		Hasher: hasher, Logger: d.Logger, Policy: usecase.Policy{
			EntitlementKey: d.Cfg.EntitlementID, ProductPeriods: d.Cfg.ProductPeriods,
			AcceptedEnvironments: d.Cfg.AcceptedEnvironments, Production: d.Env == config.EnvProduction,
			SandboxAllowlist: d.Cfg.SandboxAllowedUsers,
		},
	})
	if err != nil {
		return Core{}, err
	}
	ingestor, err := usecase.NewIngestor(usecase.IngestDeps{
		Syncer: syncer, Units: d.Units, System: d.Units, State: store.NewState(),
		Inbox: store.NewInbox(), AcceptedEnvironments: d.Cfg.AcceptedEnvironments,
		Now: d.Now, Jitter: mathrand.Float64, Logger: d.Logger,
	})
	if err != nil {
		return Core{}, err
	}
	return Core{Syncer: syncer, Ingestor: ingestor, Hasher: hasher}, nil
}

// NewUserHasher keys the user hash with the push token index pepper (required
// outside dev by config.LoadReminders); the dev stack without one uses a fixed key.
func NewUserHasher(env config.Environment, pepper config.Secret) (userhash.Hasher, error) {
	if pepper.IsZero() && env == config.EnvDev {
		return userhash.NewDev(), nil
	}
	h, err := userhash.New(pepper.RevealBytes())
	if err != nil {
		return userhash.Hasher{}, fmt.Errorf("subscriptions: user hash: %w", err)
	}
	return h, nil
}
