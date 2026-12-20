package usecase

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

const (
	// eventHeartbeat is logged at the start of every reconcile run.
	eventHeartbeat = "subscriptions_reconcile_heartbeat"
	// backlogAgeTimeout bounds the backlog age read.
	backlogAgeTimeout = 10 * time.Second
	// ModuleFlag is module_subscriptions.
	ModuleFlag = "module_subscriptions"
	// ReconcileInterval is the reconcile job's period (ADR-0019 D2).
	ReconcileInterval = 5 * time.Minute
	// DefaultReconcileRunBudget bounds a run whose context carries no deadline.
	DefaultReconcileRunBudget = 4 * time.Minute
	// sweepRunsPerDay spreads the daily sweep over the day's 5-minute runs.
	sweepRunsPerDay = 288
	// maxSweepBatch is subscription_reconcile_candidates' bound.
	maxSweepBatch = 1000
	// nearExpiryHorizon re-reads users whose access ends within 6 h (D2 b).
	nearExpiryHorizon = 6 * time.Hour
	// backlogPage is one inbox read of the backlog phase, which pages until its time
	// share or the shared read budget runs out (k6 M7-7.2: a fixed batch drained 100
	// events per run). nearExpiryBatch and reenableBatch bound their phases' items.
	backlogPage     = 100
	nearExpiryBatch = 200
	reenableBatch   = 100
	// eventRetentionDays and auditRetentionDays are the purge horizons (D4, D10).
	eventRetentionDays = 90
	auditRetentionDays = 730
	// PurgeInterval is the purge job's period.
	PurgeInterval = 24 * time.Hour
)

// Each phase's share of a run's time (code review M7-3 MAJOR 5): a slow RevenueCat
// cannot let the backlog starve the re-reads and the sweep. The sweep runs last with
// whatever time is left, at least its own share.
const (
	backlogShare    = 0.40
	nearExpiryShare = 0.20
	reenableShare   = 0.15
)

// CandidateMode is a subscription_reconcile_candidates mode.
type CandidateMode string

const (
	// ModeNearExpiry lists users whose access ends within the horizon or ended within
	// the last 24 h while renewing, not read within the hour, stalest first.
	ModeNearExpiry CandidateMode = "near_expiry"
	// ModeReenable lists non-none rows not fully read since the module came back ON.
	ModeReenable CandidateMode = "reenable"
	// ModeSweep lists every pro holder (active or in billing grace), stalest attempt first.
	ModeSweep CandidateMode = "sweep"
)

// Candidates lists users through the cc_worker definers (cc_webhook cannot list users;
// ADR-0019 D4), inside a System unit of work on the worker's pool. Every list is
// derived from the database alone (stalest last_full_read_at first), so a restarted
// worker resumes where the last one stopped and a failed read stays at the head.
type Candidates interface {
	// Users returns up to limit users of mode; since is the reenable mode's bound.
	Users(ctx context.Context, mode CandidateMode, horizon time.Duration, since time.Time, limit int) ([]domain.UserID, error)
	// SweepStats returns the active rows with pro and the oldest full read among them.
	SweepStats(ctx context.Context) (active int, oldestRead *time.Time, err error)
	// EnabledSince returns when flag was last changed while it is ON.
	EnabledSince(ctx context.Context, flag string) (time.Time, bool, error)
}

// FlagReader is the module flag check (flags.Service).
type FlagReader interface {
	Enabled(ctx context.Context, key string) bool
}

// ReconcileDeps are the reconcile job's ports.
type ReconcileDeps struct {
	Ingestor   *Ingestor
	Syncer     *Syncer
	System     tx.SystemManager // cc_worker, for Candidates
	Candidates Candidates
	Flags      FlagReader
	Hasher     UserHasher
	Now        func() time.Time
	Logger     *slog.Logger
}

// ReconcileJob is the worker job subscriptions_reconcile (ADR-0019 D2 a–d). It keeps
// no state between runs: what to read next comes from the database each run.
type ReconcileJob struct {
	ingestor   *Ingestor
	syncer     *Syncer
	system     tx.SystemManager
	candidates Candidates
	flags      FlagReader
	hasher     UserHasher
	now        func() time.Time
	logger     *slog.Logger
}

// NewReconcileJob checks the ports.
func NewReconcileJob(d ReconcileDeps) (*ReconcileJob, error) {
	if d.Ingestor == nil || d.Syncer == nil || d.System == nil || d.Candidates == nil || d.Flags == nil || d.Hasher == nil || d.Now == nil {
		return nil, errors.New("subscriptions: reconcile job needs the ingestor, syncer, worker units, candidates, flags, hasher and clock")
	}
	if d.Logger == nil {
		d.Logger = slog.New(slog.DiscardHandler)
	}
	return &ReconcileJob{
		ingestor: d.Ingestor, syncer: d.Syncer, system: d.System, candidates: d.Candidates, flags: d.Flags,
		hasher: d.Hasher, now: d.Now, logger: d.Logger,
	}, nil
}

// Name implements worker.Job.
func (j *ReconcileJob) Name() string { return "subscriptions_reconcile" }

// Interval implements worker.Job.
func (j *ReconcileJob) Interval() time.Duration { return ReconcileInterval }

// reconcileRun is one run's counts, logged once as the run's metrics.
type reconcileRun struct {
	backlog         DueReport
	nearExpiryRead  int
	reenableRead    int
	sweepRead       int
	readFailed      map[string]int
	mismatch        map[string]int
	sweepLagSeconds int64
	// backlogAgeSeconds is the oldest pending event's age after the backlog phase.
	backlogAgeSeconds int64
	budgetSpent       []string
	phasesOutOfTime   []string
	sweepActiveCount  int
}

// Run implements worker.Job: the inbox backlog, near-expiry re-reads, the re-enable
// pass and the paced daily sweep, each within its own share of the run's time and
// item bound. A spent budget share ends that phase only (the backlog and re-reads
// draw from the reserved share, the sweep from its own).
func (j *ReconcileJob) Run(ctx context.Context) error {
	enabled := j.flags.Enabled(ctx, ModuleFlag)
	// One line per run whatever the flag says: its absence alerts on a dead worker (M7-4.5).
	j.logger.InfoContext(ctx, eventHeartbeat, slog.String("event", eventHeartbeat), slog.Bool("module_enabled", enabled))
	if !enabled {
		return nil
	}
	start := time.Now()
	total := DefaultReconcileRunBudget
	if deadline, ok := ctx.Deadline(); ok {
		total = time.Until(deadline)
	}
	run := &reconcileRun{readFailed: map[string]int{}, mismatch: map[string]int{}}
	var errs []error
	phases := []struct {
		name  string
		share float64
		do    func(context.Context, *reconcileRun) error
	}{
		{"backlog", backlogShare, j.backlog},
		{"near_expiry", nearExpiryShare, j.nearExpiry},
		{"reenable", reenableShare, j.reenable},
		{"sweep", 1, j.sweep},
	}
	for _, phase := range phases {
		if ctx.Err() != nil {
			break
		}
		phaseCtx, cancel := context.WithTimeout(ctx, time.Duration(float64(total)*phase.share))
		err := phase.do(phaseCtx, run)
		outOfTime := phaseCtx.Err() != nil && ctx.Err() == nil
		cancel()
		switch {
		case outOfTime:
			run.phasesOutOfTime = append(run.phasesOutOfTime, phase.name)
		case errors.Is(err, domain.ErrReadBudgetSpent):
			run.budgetSpent = append(run.budgetSpent, phase.name)
		case err != nil:
			errs = append(errs, fmt.Errorf("subscriptions reconcile %s: %w", phase.name, err))
		}
	}
	j.report(ctx, run, time.Since(start))
	return errors.Join(errs...)
}

func (j *ReconcileJob) backlog(ctx context.Context, run *reconcileRun) error {
	report, err := j.ingestor.ProcessDue(ctx, domain.PurposeReconcile, backlogPage)
	run.backlog = report
	// Read past the phase's deadline (a phase that ran out of time still reports the
	// age), but bounded: a hung database must not stall the run or shutdown.
	ageCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), backlogAgeTimeout)
	defer cancel()
	age, ageErr := j.ingestor.BacklogAge(ageCtx)
	run.backlogAgeSeconds = int64(age / time.Second)
	return errors.Join(err, ageErr)
}

func (j *ReconcileJob) nearExpiry(ctx context.Context, run *reconcileRun) error {
	users, err := j.list(ctx, ModeNearExpiry, nearExpiryHorizon, time.Time{}, nearExpiryBatch)
	if err != nil {
		return err
	}
	read, err := j.readEach(ctx, run, "near_expiry", users, domain.PurposeReconcile)
	run.nearExpiryRead = read
	return err
}

// reenable re-reads every non-none row not fully read since module_subscriptions was
// last turned ON (D1: events were refused with 404 while OFF). The bound is the flag
// row itself, so a restart during or after the OFF window loses nothing.
func (j *ReconcileJob) reenable(ctx context.Context, run *reconcileRun) error {
	var since time.Time
	var on bool
	err := j.system.System(ctx, func(ctx context.Context) error {
		var err error
		since, on, err = j.candidates.EnabledSince(ctx, ModuleFlag)
		return err
	})
	if err != nil || !on {
		return err
	}
	users, err := j.list(ctx, ModeReenable, 0, since, reenableBatch)
	if err != nil {
		return err
	}
	read, err := j.readEach(ctx, run, "reenable", users, domain.PurposeReconcile)
	run.reenableRead = read
	return err
}

// sweep re-reads ceil(holders/288) pro holders (active or in billing grace) per run,
// stalest attempt first, so each holder is re-read within a day (T4: a lost refund or
// chargeback delivery). A read that fails moves its user behind the others and is
// retried on the next pass.
func (j *ReconcileJob) sweep(ctx context.Context, run *reconcileRun) error {
	var active int
	var oldest *time.Time
	err := j.system.System(ctx, func(ctx context.Context) error {
		var err error
		active, oldest, err = j.candidates.SweepStats(ctx)
		return err
	})
	if err != nil {
		return fmt.Errorf("sweep stats: %w", err)
	}
	run.sweepActiveCount = active
	if oldest != nil {
		run.sweepLagSeconds = int64(j.now().Sub(*oldest) / time.Second)
	}
	perRun := sweepPerRun(active)
	if perRun == 0 {
		return nil
	}
	users, err := j.list(ctx, ModeSweep, 0, time.Time{}, perRun)
	if err != nil {
		return err
	}
	for _, user := range users {
		result, err := j.syncer.SyncUser(ctx, user, domain.PurposeSweep)
		if err != nil {
			if stop := j.readFailed(ctx, run, "sweep", user, err); stop {
				return err
			}
			continue
		}
		run.sweepRead++
		j.reportMismatch(ctx, run, result)
	}
	return nil
}

// readEach pulls users in order; it stops at a spent budget or the phase's deadline.
func (j *ReconcileJob) readEach(ctx context.Context, run *reconcileRun, phase string, users []domain.UserID, purpose domain.ReadPurpose) (int, error) {
	read := 0
	for _, user := range users {
		if _, err := j.syncer.SyncUser(ctx, user, purpose); err != nil {
			if j.readFailed(ctx, run, phase, user, err) {
				return read, err
			}
			continue
		}
		read++
	}
	return read, nil
}

// reportMismatch counts, and logs as an alertable event, each user whose stored
// decision the sweep read changed (pro_revoked: a lost revocation).
func (j *ReconcileJob) reportMismatch(ctx context.Context, run *reconcileRun, result SyncResult) {
	for _, change := range result.Users {
		reason := mismatchReason(change)
		if reason == "" {
			continue
		}
		run.mismatch[reason]++
		j.logger.WarnContext(ctx, "subscriptions_sweep_mismatch", alertEvent("subscriptions_sweep_mismatch"),
			slog.String("reason", reason), slog.String("user_hash", j.hasher.Hash(change.User)))
	}
}

func mismatchReason(change UserChange) string {
	switch {
	case !change.Applied:
		return ""
	case change.Before.Held && !change.After.Held:
		return "pro_revoked"
	case !change.Before.Held && change.After.Held:
		return "pro_granted"
	case change.Before.Held && !change.Before.EndsAt.Equal(change.After.EndsAt):
		return "expiry_changed"
	default:
		return ""
	}
}

// readFailed counts a failed read and records it as the user's last attempt, so
// stalest-first lists put the user behind everyone else and retry it next pass (N1:
// one broken customer cannot stall the sweep). Consecutive failures are an alertable
// event. It reports whether the phase must stop (budget share spent or time up).
func (j *ReconcileJob) readFailed(ctx context.Context, run *reconcileRun, phase string, user domain.UserID, err error) bool {
	if errors.Is(err, domain.ErrReadBudgetSpent) || ctx.Err() != nil {
		return true
	}
	run.readFailed[phase]++
	failures, markErr := j.syncer.markAttempt(ctx, user, j.now())
	attrs := []any{alertEvent("subscriptions_reconcile_read_failed"), slog.String("phase", phase),
		slog.String("cause", errorClass(err)), slog.Int("consecutive_failures", failures),
		slog.String("user_hash", j.hasher.Hash(user))}
	if markErr != nil {
		attrs = append(attrs, slog.String("mark_attempt", errorClass(markErr)))
	}
	j.logger.WarnContext(ctx, "subscriptions_reconcile_read_failed", attrs...)
	return false
}

// report logs the run's metrics (counts only, no ids), as the repo's other jobs do:
// subscriptions_reconcile_{backlog,reads,read_failed}_total, subscriptions_sweep_
// mismatch_total{reason}, the subscriptions_sweep_lag_seconds gauge and the
// backlog_oldest_age_seconds gauge.
func (j *ReconcileJob) report(ctx context.Context, run *reconcileRun, took time.Duration) {
	j.logger.InfoContext(ctx, "subscriptions reconcile run finished",
		slog.String("event", "subscriptions_reconcile_run"), slog.String("job", j.Name()),
		slog.Group("backlog", slog.Int("attempted", run.backlog.Attempted), slog.Int("processed", run.backlog.Processed),
			slog.Int("failed", run.backlog.Failed), slog.Int("gave_up", run.backlog.GaveUp)),
		slog.Group("reads", slog.Int("near_expiry", run.nearExpiryRead), slog.Int("reenable", run.reenableRead),
			slog.Int("sweep", run.sweepRead)),
		slog.Any("read_failed", run.readFailed),
		slog.Group("sweep_mismatch", slog.Int("pro_revoked", run.mismatch["pro_revoked"]),
			slog.Int("pro_granted", run.mismatch["pro_granted"]), slog.Int("expiry_changed", run.mismatch["expiry_changed"])),
		slog.Int("sweep_active", run.sweepActiveCount), slog.Int64("sweep_lag_seconds", run.sweepLagSeconds),
		slog.Int64("backlog_oldest_age_seconds", run.backlogAgeSeconds),
		slog.Any("budget_spent", run.budgetSpent), slog.Any("out_of_time", run.phasesOutOfTime),
		slog.Int64("took_ms", took.Milliseconds()))
}

func (j *ReconcileJob) list(ctx context.Context, mode CandidateMode, horizon time.Duration, since time.Time, limit int) ([]domain.UserID, error) {
	var users []domain.UserID
	err := j.system.System(ctx, func(ctx context.Context) error {
		var err error
		users, err = j.candidates.Users(ctx, mode, horizon, since, limit)
		return err
	})
	if err != nil {
		return nil, fmt.Errorf("%s candidates: %w", mode, err)
	}
	return users, nil
}

// sweepPerRun is ceil(active / 288), bounded by the definer's limit.
func sweepPerRun(active int) int {
	return min((active+sweepRunsPerDay-1)/sweepRunsPerDay, maxSweepBatch)
}

// Purger runs the retention definers on the worker's pool.
type Purger interface {
	PurgeEvents(ctx context.Context, days int) (int, error)
	PurgeAudit(ctx context.Context, days int) (int, error)
}

// PurgeDeps are the purge job's ports.
type PurgeDeps struct {
	System tx.SystemManager // cc_worker
	Purger Purger
	Logger *slog.Logger
}

// PurgeJob is the worker job revenuecat_events_purge: inbox rows after 90 days (D4)
// and entitlement audit rows after 2 years (D10). It runs whatever the module flag
// says: retention is owed for data already stored.
type PurgeJob struct {
	system tx.SystemManager
	purger Purger
	logger *slog.Logger
}

// NewPurgeJob checks the ports.
func NewPurgeJob(d PurgeDeps) (*PurgeJob, error) {
	if d.System == nil || d.Purger == nil {
		return nil, errors.New("subscriptions: purge job needs the worker units and the purger")
	}
	if d.Logger == nil {
		d.Logger = slog.New(slog.DiscardHandler)
	}
	return &PurgeJob{system: d.System, purger: d.Purger, logger: d.Logger}, nil
}

// Name implements worker.Job.
func (j *PurgeJob) Name() string { return "revenuecat_events_purge" }

// Interval implements worker.Job.
func (j *PurgeJob) Interval() time.Duration { return PurgeInterval }

// Run implements worker.Job.
func (j *PurgeJob) Run(ctx context.Context) error {
	var events, audit int
	err := j.system.System(ctx, func(ctx context.Context) error {
		var err error
		if events, err = j.purger.PurgeEvents(ctx, eventRetentionDays); err != nil {
			return err
		}
		audit, err = j.purger.PurgeAudit(ctx, auditRetentionDays)
		return err
	})
	if err != nil {
		return fmt.Errorf("subscriptions: purge: %w", err)
	}
	j.logger.InfoContext(ctx, "subscriptions_purged", slog.Int("events", events), slog.Int("audit", audit))
	return nil
}
