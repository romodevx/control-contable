// Command worker is the composition root of the background worker (ADR-0001
// O8, docs/architecture/c4.md): it loads the configuration, checks that it
// runs as a plain runtime role (cc_worker), registers the jobs and runs them
// on the instance that holds the leader lock (pg_try_advisory_lock on a
// dedicated connection) until SIGINT/SIGTERM. Shutdown cancels the running
// jobs, waits for them and then resigns, so a standby takes over at once.
//
// Jobs: the records purge (M9-08, every hour, whatever the module flags say),
// the auth email delivery (every 5 seconds: the emails register and resend
// queue, opened with the API's AUTH_OUTBOX_KEY and sent through the dev log
// sender until a provider is chosen) and the reminders (M9-06, every 5 minutes, a no-op while module_reminders
// is OFF), which open the push tokens with the API's PUSH_TOKEN_* keys and
// send through the push sender (M9-07) built at startup from FCM_PROJECT_ID /
// FCM_CREDENTIALS_JSON, disabled when no project is set, and the key re-seal
// (ADR-0012, every 15 minutes), which moves sealed columns to their active
// key and reports how many rows are still on an old one. Every job runs its
// database work through tx.Manager's
// System unit of work (no user context; SECURITY DEFINER functions such as
// due_reminder_users) or a per-user unit of work.
package main

import (
	"context"
	"database/sql"
	"fmt"
	"io"
	"log/slog"
	"os"
	"os/signal"
	"syscall"
	"time"

	_ "github.com/jackc/pgx/v5/stdlib" // registers the "pgx" database/sql driver

	"github.com/romodevx/control-contable/backend/cmd/internal/sealing"
	authinfra "github.com/romodevx/control-contable/backend/internal/auth/infra"
	authusecase "github.com/romodevx/control-contable/backend/internal/auth/usecase"
	keyrotation "github.com/romodevx/control-contable/backend/internal/keyrotation/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/logging"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/worker"
	reminders "github.com/romodevx/control-contable/backend/internal/reminders/usecase"
	retentioninfra "github.com/romodevx/control-contable/backend/internal/retention/infra"
	retention "github.com/romodevx/control-contable/backend/internal/retention/usecase"
)

// roleCheckTimeout bounds the startup check of the runtime database role.
const roleCheckTimeout = 10 * time.Second

func main() {
	if err := runUntilSignal(); err != nil {
		fmt.Fprintln(os.Stderr, "worker:", err)
		os.Exit(1)
	}
}

func runUntilSignal() error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	return run(ctx, os.LookupEnv, os.Stdout)
}

// run loads the configuration and runs the jobs until ctx is done.
func run(ctx context.Context, lookup config.Lookup, logOut io.Writer) error {
	cfg, err := config.LoadWorker(ctx, lookup, config.NewEnvSecrets(lookup))
	if err != nil {
		return err
	}
	keys, err := config.LoadReminders(ctx, lookup, config.NewEnvSecrets(lookup), cfg.Env, config.Auth{}, config.Taxpayers{})
	if err != nil {
		return err
	}
	outbox, err := config.LoadAuthOutbox(ctx, lookup, config.NewEnvSecrets(lookup), config.Auth{})
	if err != nil {
		return err
	}
	resealKeys, err := config.LoadResealKeys(ctx, lookup, config.NewEnvSecrets(lookup), keys, outbox)
	if err != nil {
		return err
	}
	logger := logging.New(logOut, cfg.LogLevel)
	push, err := newPushSender(ctx, cfg.Push, logger)
	if err != nil {
		return err
	}
	pool, err := pgdb.Open(cfg.DatabaseURL.Reveal())
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer closeDatabase(pool, logger)
	if err := guardRuntimeRole(ctx, cfg.Env, pool, "cc_worker"); err != nil {
		return err
	}
	// The cc_webhook pool exists only while module_subscriptions is configured;
	// DatabaseURL is zero otherwise, and boot needs no pool.
	var subscriptionPool *sql.DB
	if !cfg.Subscriptions.DatabaseURL.IsZero() {
		subscriptionPool, err = pgdb.Open(cfg.Subscriptions.DatabaseURL.Reveal())
		if err != nil {
			return fmt.Errorf("open subscriptions database: %w", err)
		}
		defer closeDatabase(subscriptionPool, logger)
		checkCtx, cancel := context.WithTimeout(ctx, roleCheckTimeout)
		err = pgdb.CheckRuntimeRoleAs(checkCtx, subscriptionPool, "cc_webhook")
		cancel()
		if err != nil {
			return fmt.Errorf("refusing to start: subscriptions database role: %w", err)
		}
	}
	reg, err := newRegistry(jobWiring{
		pool: pool, logger: logger, push: push, reminderKeys: keys, outbox: outbox, resealKeys: resealKeys,
		env: cfg.Env, now: clock.NewSystem(), subscriptions: cfg.Subscriptions, subscriptionPool: subscriptionPool,
	})
	if err != nil {
		return err
	}
	runner, err := newRunner(pool, reg, logger)
	if err != nil {
		return err
	}
	return runner.Run(ctx)
}

// recordsPurgeTimeout bounds one run of the records purge (its passes are
// short transactions; a run cut short resumes on the next tick).
const recordsPurgeTimeout = 10 * time.Minute

// scheduledJob is a production job with the timeout each of its runs gets.
type scheduledJob struct {
	job     worker.Job
	timeout time.Duration
}

// jobWiring is what the production jobs need from the composition root.
type jobWiring struct {
	pool   *sql.DB // cc_worker
	logger *slog.Logger
	// push is the reminders' sender (M9-07).
	push reminders.PushSender
	// reminderKeys are the push token keys the API seals with (M9-06).
	reminderKeys config.Reminders
	// outbox is the key the API seals the queued auth emails with.
	outbox config.AuthOutbox
	// resealKeys are the RFC and email keys, given to the worker only for a
	// key rotation (ADR-0012); zero ones are not re-sealed.
	resealKeys config.ResealKeys
	// env decides whether the dev log sender reveals codes (dev only).
	env config.Environment
	// now is the reminder job's and its estimate's clock.
	now clock.Clock
	// subscriptions and subscriptionPool (cc_webhook) build subscriptions_reconcile;
	// the job is not built while either is unset.
	subscriptions    config.Subscriptions
	subscriptionPool *sql.DB
}

// newRegistry registers the production jobs (newJobs).
func newRegistry(w jobWiring) (*worker.Registry, error) {
	jobs, err := newJobs(w)
	if err != nil {
		return nil, err
	}
	reg := &worker.Registry{}
	for _, j := range jobs {
		if err := reg.Register(j.job, j.timeout); err != nil {
			return nil, err
		}
	}
	return reg, nil
}

// newJobs builds the production jobs over w.pool (cc_worker), in
// registration order. Module jobs check their flag on every run and skip
// while the module is effectively OFF (feature_flags is readable by
// cc_worker); the records purge and the auth email delivery never do
// (MODULE-reminders §3; an email queued before module_auth went OFF is still
// delivered). In dev without push token keys the reminder job is not built
// (logged); outside dev config requires them.
func newJobs(w jobWiring) ([]scheduledJob, error) {
	units, err := pgdb.NewTxManager(w.pool)
	if err != nil {
		return nil, err
	}
	purge, err := retention.NewPurgeJob(retention.PurgeDeps{
		System: units, Purger: retentioninfra.NewPurger(), Logger: w.logger,
		BatchSize: retention.DefaultBatchSize, MaxBatches: retention.DefaultMaxBatches,
	})
	if err != nil {
		return nil, err
	}
	delivery, err := newEmailDeliveryJob(units, w)
	if err != nil {
		return nil, err
	}
	jobs := []scheduledJob{
		{job: purge, timeout: recordsPurgeTimeout},
		{job: delivery, timeout: authusecase.DeliveryRunTimeout},
	}
	if hasReminderKeys(w.reminderKeys) {
		job, err := newReminderJob(w.pool, units, w.logger, w.push, w.reminderKeys, w.now)
		if err != nil {
			return nil, err
		}
		jobs = append(jobs, scheduledJob{job: job, timeout: remindersTimeout})
	} else {
		w.logger.Warn("reminders disabled", slog.String("reason", "PUSH_TOKEN_ENC_KEY / PUSH_TOKEN_INDEX_PEPPER are not set"))
	}
	reseal, err := newKeyResealJob(units, w)
	if err != nil {
		return nil, err
	}
	jobs = append(jobs, scheduledJob{job: reseal, timeout: keyrotation.RunTimeout})
	subscriptionsPurge, err := newSubscriptionsPurgeJob(units, w)
	if err != nil {
		return nil, err
	}
	jobs = append(jobs, subscriptionsPurge)
	if !w.subscriptions.Enabled || w.subscriptionPool == nil {
		return jobs, nil
	}
	reconcile, err := newSubscriptionsReconcileJob(units, w)
	if err != nil {
		return nil, err
	}
	return append(jobs, reconcile), nil
}

// newEmailDeliveryJob wires the auth email delivery: the outbox opened with
// the API's key and the provider-agnostic sender (the dev log sender until a
// provider is chosen, OB2: it reveals codes in dev only).
func newEmailDeliveryJob(units *pgdb.TxManager, w jobWiring) (*authusecase.EmailDeliveryJob, error) {
	keyring, err := sealing.Keyring(w.outbox.KeyID, w.outbox.Key.RevealBytes(), w.outbox.Previous)
	if err != nil {
		return nil, fmt.Errorf("auth email delivery: outbox keyring: %w", err)
	}
	return authusecase.NewEmailDeliveryJob(authusecase.DeliveryDeps{
		System: units, Queue: authinfra.NewOutbox(keyring), Sender: authinfra.NewLogSender(w.logger, w.env),
		Logger: w.logger, BatchSize: authusecase.DefaultDeliveryBatch, MaxBatches: authusecase.DefaultDeliveryBatches,
	})
}

// newRunner builds the Runner over pool (cc_worker); the leader lock is held
// on one connection of that pool while this instance leads.
func newRunner(pool *sql.DB, reg *worker.Registry, logger *slog.Logger, opts ...worker.Option) (*worker.Runner, error) {
	elector, err := pgdb.NewAdvisoryLeader(pool, pgdb.WorkerLeaderLockKey)
	if err != nil {
		return nil, err
	}
	return worker.NewRunner(reg, elector, append([]worker.Option{worker.WithLogger(logger)}, opts...)...)
}

// guardRuntimeRole refuses to run, outside dev, unless the pool is logged in
// as a plain runtime role that RLS binds (never cc_owner, a superuser or a
// BYPASSRLS role); the same check as the API's. Outside dev a database that is
// down at boot keeps the worker from starting (fail closed). Dev is not
// checked, so the local stack can start before its database.
func guardRuntimeRole(ctx context.Context, env config.Environment, pool *sql.DB, expectedRole string) error {
	if env == config.EnvDev {
		return nil
	}
	ctx, cancel := context.WithTimeout(ctx, roleCheckTimeout)
	defer cancel()
	if err := pgdb.CheckRuntimeRoleAs(ctx, pool, expectedRole); err != nil {
		return fmt.Errorf("refusing to start: runtime database role: %w", err)
	}
	return nil
}

func closeDatabase(pool *sql.DB, logger *slog.Logger) {
	if err := pool.Close(); err != nil {
		logger.Warn("close database pool", slog.Any("error", err))
	}
}
