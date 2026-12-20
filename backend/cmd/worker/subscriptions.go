package main

import (
	"fmt"
	"time"

	subscriptionscore "github.com/romodevx/control-contable/backend/cmd/internal/subscriptions"
	"github.com/romodevx/control-contable/backend/internal/platform/flags"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagsgorm"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

const (
	// subscriptionsReconcileTimeout bounds one reconcile run: below its 5-minute
	// interval; each RevenueCat read has its own deadline in rcv2.
	subscriptionsReconcileTimeout = 4 * time.Minute
	// subscriptionsPurgeTimeout bounds one purge run (two DELETEs by received_at /
	// occurred_at; a run cut short resumes on the next day).
	subscriptionsPurgeTimeout = 10 * time.Minute
)

// newSubscriptionsPurgeJob wires revenuecat_events_purge over the cc_worker definers.
func newSubscriptionsPurgeJob(units *pgdb.TxManager, w jobWiring) (scheduledJob, error) {
	job, err := usecase.NewPurgeJob(usecase.PurgeDeps{System: units, Purger: store.NewWorker(), Logger: w.logger})
	if err != nil {
		return scheduledJob{}, err
	}
	return scheduledJob{job: job, timeout: subscriptionsPurgeTimeout}, nil
}

// newSubscriptionsReconcileJob wires subscriptions_reconcile (ADR-0019 D2/D4): user ids
// come from the cc_worker definers on units, every write goes through the cc_webhook
// pool, and RevenueCat reads spend the shared budget through cc_worker's grants.
func newSubscriptionsReconcileJob(units *pgdb.TxManager, w jobWiring) (scheduledJob, error) {
	webhookUnits, err := pgdb.NewTxManager(w.subscriptionPool)
	if err != nil {
		return scheduledJob{}, err
	}
	core, err := subscriptionscore.New(subscriptionscore.Deps{
		Env: w.env, Cfg: w.subscriptions, Pepper: w.reminderKeys.PushTokenIndexPepper, BudgetPool: w.pool,
		Units: webhookUnits, Now: w.now.Now, Logger: w.logger,
	})
	if err != nil {
		return scheduledJob{}, fmt.Errorf("worker: %w", err)
	}
	g, err := flagsgorm.Open(w.pool)
	if err != nil {
		return scheduledJob{}, fmt.Errorf("subscriptions: flags: %w", err)
	}
	job, err := usecase.NewReconcileJob(usecase.ReconcileDeps{
		Ingestor: core.Ingestor, Syncer: core.Syncer, System: units, Candidates: store.NewWorker(),
		Flags: flags.NewService(flagsgorm.NewReader(g), flags.WithLogger(w.logger)), Hasher: core.Hasher,
		Now: w.now.Now, Logger: w.logger,
	})
	if err != nil {
		return scheduledJob{}, err
	}
	return scheduledJob{job: job, timeout: subscriptionsReconcileTimeout}, nil
}
