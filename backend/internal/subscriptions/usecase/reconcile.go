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
	// ModuleFlag is module_subscriptions.
	ModuleFlag = "module_subscriptions"
	// ReconcileInterval is the reconcile job's period (ADR-0019 D2).
	ReconcileInterval = 5 * time.Minute
	// sweepRunsPerDay spreads the daily sweep over the day's 5-minute runs.
	sweepRunsPerDay = 288
	// maxSweepBatch is subscription_reconcile_users' bound.
	maxSweepBatch = 1000
	// nearExpiryHorizon re-reads users whose access ends within 6 h (D2 b).
	nearExpiryHorizon = 6 * time.Hour
	// recentPull is how long a near-expiry user is not re-read again.
	recentPull = time.Hour
	// backlogBatch, nearExpiryBatch and reenableBatch bound one run's work.
	backlogBatch    = 100
	nearExpiryBatch = 200
	reenableBatch   = 100
	// eventRetentionDays and auditRetentionDays are the purge horizons (D4, D10).
	eventRetentionDays = 90
	auditRetentionDays = 730
	// PurgeInterval is the purge job's period.
	PurgeInterval = 24 * time.Hour
)

// CandidateMode is a subscription_reconcile_users mode.
type CandidateMode string

const (
	// ModeNearExpiry lists users whose access ends within the horizon or has ended.
	ModeNearExpiry CandidateMode = "near_expiry"
	// ModeReenable lists every non-none row once after a flag re-enable.
	ModeReenable CandidateMode = "reenable"
	// ModeSweep lists active users holding pro along a user_id cursor.
	ModeSweep CandidateMode = "sweep"
)

// Candidates lists users through the cc_worker definers (cc_webhook cannot list users;
// ADR-0019 D4), inside a System unit of work on the worker's pool.
type Candidates interface {
	Users(ctx context.Context, mode CandidateMode, horizon time.Duration, after domain.UserID, limit int) ([]domain.UserID, error)
	// SweepStats returns the active rows with pro and the oldest full read among them.
	SweepStats(ctx context.Context) (active int, oldestRead *time.Time, err error)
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

// ReconcileJob is the worker job subscriptions_reconcile (ADR-0019 D2 a–d). Its
// in-memory state (sweep cursor, recent pulls, last flag state) lives in the leading
// worker; a new leader restarts the sweep cursor at the beginning, which only moves
// some users' daily read earlier.
type ReconcileJob struct {
	ingestor   *Ingestor
	syncer     *Syncer
	system     tx.SystemManager
	candidates Candidates
	flags      FlagReader
	hasher     UserHasher
	now        func() time.Time
	logger     *slog.Logger

	reenableBatch int
	seenOff       bool
	reenabling    bool
	reenableAfter domain.UserID
	sweepAfter    domain.UserID
	recent        map[domain.UserID]time.Time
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
		hasher: d.Hasher, now: d.Now, logger: d.Logger, reenableBatch: reenableBatch,
		recent: map[domain.UserID]time.Time{},
	}, nil
}

// Name implements worker.Job.
func (j *ReconcileJob) Name() string { return "subscriptions_reconcile" }

// Interval implements worker.Job.
func (j *ReconcileJob) Interval() time.Duration { return ReconcileInterval }

// Run implements worker.Job: the inbox backlog, near-expiry re-reads, the re-enable
// sweep and the paced daily sweep, in that priority. A spent budget share ends the
// step (the backlog and re-reads draw from the reserved share, the sweep from its own).
func (j *ReconcileJob) Run(ctx context.Context) error {
	if !j.flags.Enabled(ctx, ModuleFlag) {
		j.seenOff = true
		return nil
	}
	if j.seenOff {
		j.seenOff, j.reenabling, j.reenableAfter = false, true, ""
	}
	if _, err := j.ingestor.ProcessDue(ctx, domain.PurposeReconcile, backlogBatch); err != nil && !errors.Is(err, domain.ErrReadBudgetSpent) {
		return err
	}
	if err := j.nearExpiry(ctx); err != nil {
		return err
	}
	if err := j.reenable(ctx); err != nil {
		return err
	}
	return j.sweep(ctx)
}

func (j *ReconcileJob) nearExpiry(ctx context.Context) error {
	users, err := j.list(ctx, ModeNearExpiry, nearExpiryHorizon, "", nearExpiryBatch)
	if err != nil {
		return err
	}
	now := j.now()
	for id, at := range j.recent {
		if now.Sub(at) >= recentPull {
			delete(j.recent, id)
		}
	}
	for _, user := range users {
		if _, pulled := j.recent[user]; pulled {
			continue
		}
		if _, err := j.syncer.SyncUser(ctx, user, domain.PurposeReconcile); err != nil {
			if stop := j.readFailed(ctx, "near_expiry", user, err); stop {
				return nil
			}
			continue
		}
		j.recent[user] = now
	}
	return nil
}

func (j *ReconcileJob) reenable(ctx context.Context) error {
	if !j.reenabling {
		return nil
	}
	users, err := j.list(ctx, ModeReenable, 0, j.reenableAfter, j.reenableBatch)
	if err != nil {
		return err
	}
	for _, user := range users {
		if _, err := j.syncer.SyncUser(ctx, user, domain.PurposeReconcile); err != nil && j.readFailed(ctx, "reenable", user, err) {
			return nil
		}
		j.reenableAfter = user
	}
	if len(users) < j.reenableBatch {
		j.reenabling = false
		j.logger.InfoContext(ctx, "subscriptions_reenable_sweep_done")
	}
	return nil
}

func (j *ReconcileJob) sweep(ctx context.Context) error {
	var active int
	var oldest *time.Time
	err := j.system.System(ctx, func(ctx context.Context) error {
		var err error
		active, oldest, err = j.candidates.SweepStats(ctx)
		return err
	})
	if err != nil {
		return fmt.Errorf("subscriptions: sweep stats: %w", err)
	}
	if oldest != nil {
		j.logger.InfoContext(ctx, "subscriptions_sweep_lag", slog.Int64("lag_seconds", int64(j.now().Sub(*oldest)/time.Second)))
	}
	perRun := sweepPerRun(active)
	if perRun == 0 {
		return nil
	}
	users, err := j.list(ctx, ModeSweep, 0, j.sweepAfter, perRun)
	if err != nil {
		return err
	}
	for _, user := range users {
		result, err := j.syncer.SyncUser(ctx, user, domain.PurposeSweep)
		if err != nil {
			if errors.Is(err, domain.ErrReadBudgetSpent) {
				j.logger.InfoContext(ctx, "subscriptions_sweep_yield")
				return nil
			}
			if j.readFailed(ctx, "sweep", user, err) {
				return nil
			}
		}
		j.reportMismatch(ctx, result)
		j.sweepAfter = user
	}
	if len(users) < perRun {
		j.sweepAfter = "" // the day's pass is complete: start over
	}
	return nil
}

// reportMismatch logs subscriptions_sweep_mismatch{reason} for each user whose stored
// decision the sweep read changed (alert on pro_revoked: a lost revocation).
func (j *ReconcileJob) reportMismatch(ctx context.Context, result SyncResult) {
	for _, change := range result.Users {
		if !change.Applied {
			continue
		}
		reason := ""
		switch {
		case change.Before.Held && !change.After.Held:
			reason = "pro_revoked"
		case !change.Before.Held && change.After.Held:
			reason = "pro_granted"
		case change.Before.Held && !change.Before.EndsAt.Equal(change.After.EndsAt):
			reason = "expiry_changed"
		}
		if reason != "" {
			j.logger.WarnContext(ctx, "subscriptions_sweep_mismatch", slog.String("reason", reason),
				slog.String("user_hash", j.hasher.Hash(change.User)))
		}
	}
}

// readFailed logs a failed read; it reports whether the step must stop (the budget
// share is spent).
func (j *ReconcileJob) readFailed(ctx context.Context, step string, user domain.UserID, err error) bool {
	if errors.Is(err, domain.ErrReadBudgetSpent) {
		return true
	}
	j.logger.WarnContext(ctx, "subscriptions_reconcile_read_failed", slog.String("step", step),
		slog.String("cause", errorClass(err)), slog.String("user_hash", j.hasher.Hash(user)))
	return errors.Is(err, context.Canceled) || errors.Is(err, context.DeadlineExceeded)
}

func (j *ReconcileJob) list(ctx context.Context, mode CandidateMode, horizon time.Duration, after domain.UserID, limit int) ([]domain.UserID, error) {
	var users []domain.UserID
	err := j.system.System(ctx, func(ctx context.Context) error {
		var err error
		users, err = j.candidates.Users(ctx, mode, horizon, after, limit)
		return err
	})
	if err != nil {
		return nil, fmt.Errorf("subscriptions: %s candidates: %w", mode, err)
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
