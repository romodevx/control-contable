package usecase

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"slices"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

type candidateCall struct {
	mode  CandidateMode
	since time.Time
	limit int
}

// fakeCandidates answers the cc_worker definers from the fake state, the way the SQL
// does: stalest mirror (rc_state_at = last_full_read_at) first, nothing in memory.
type fakeCandidates struct {
	mu           sync.Mutex
	state        *fakeState
	nearExpiry   []domain.UserID
	enabledSince time.Time
	enabled      bool
	calls        []candidateCall
	purged       []string
}

func (f *fakeCandidates) Users(ctx context.Context, mode CandidateMode, _ time.Duration, since time.Time, limit int) ([]domain.UserID, error) {
	if u, ok := inUnit(ctx); !ok || !u.system {
		return nil, errors.New("fake candidates: outside a System unit of work")
	}
	f.mu.Lock()
	f.calls = append(f.calls, candidateCall{mode, since, limit})
	f.mu.Unlock()
	var users []domain.UserID
	switch mode {
	case ModeNearExpiry:
		users = slices.Clone(f.nearExpiry)
	case ModeReenable:
		users = f.stalest(func(m Mirror, _ bool) bool { return m.State != domain.StateNone && m.StateAt.Before(since) })
	case ModeSweep:
		users = f.stalest(func(m Mirror, pro bool) bool { return m.State == domain.StateActive && pro })
	}
	return users[:min(limit, len(users))], nil
}

func (f *fakeCandidates) stalest(keep func(Mirror, bool) bool) []domain.UserID {
	f.state.mu.Lock()
	defer f.state.mu.Unlock()
	var rows []Mirror
	for user, m := range f.state.mirrors {
		if _, pro := f.state.pros[user]; keep(m, pro) {
			rows = append(rows, m)
		}
	}
	// last_attempt_at: the later of the last stored read and the last failed attempt.
	attempted := func(m Mirror) time.Time {
		if at, ok := f.state.attempts[m.UserID]; ok && at.After(m.StateAt) {
			return at
		}
		return m.StateAt
	}
	slices.SortFunc(rows, func(a, b Mirror) int {
		return cmp.Or(attempted(a).Compare(attempted(b)), cmp.Compare(a.UserID, b.UserID))
	})
	users := make([]domain.UserID, len(rows))
	for i, m := range rows {
		users[i] = m.UserID
	}
	return users
}

func (f *fakeCandidates) SweepStats(context.Context) (int, *time.Time, error) {
	users := f.stalest(func(m Mirror, pro bool) bool { return m.State == domain.StateActive && pro })
	if len(users) == 0 {
		return 0, nil, nil
	}
	f.state.mu.Lock()
	defer f.state.mu.Unlock()
	oldest := f.state.mirrors[users[0]].StateAt
	return len(users), &oldest, nil
}

func (f *fakeCandidates) EnabledSince(context.Context, string) (time.Time, bool, error) {
	return f.enabledSince, f.enabled, nil
}

func (f *fakeCandidates) PurgeEvents(_ context.Context, days int) (int, error) {
	f.purged = append(f.purged, fmt.Sprintf("events/%d", days))
	return 3, nil
}

func (f *fakeCandidates) PurgeAudit(_ context.Context, days int) (int, error) {
	f.purged = append(f.purged, fmt.Sprintf("audit/%d", days))
	return 1, nil
}

type fakeFlags struct{ on bool }

func (f *fakeFlags) Enabled(context.Context, string) bool { return f.on }

type reconcileEnv struct {
	*ingestEnv
	candidates *fakeCandidates
	flags      *fakeFlags
}

func newReconcileEnv(t *testing.T, users ...domain.UserID) reconcileEnv {
	ing := newIngestEnv(t, users...)
	ing.source.clock = func() time.Time { return ing.now }
	return reconcileEnv{
		ingestEnv:  ing,
		candidates: &fakeCandidates{state: ing.state},
		flags:      &fakeFlags{on: true},
	}
}

// job builds a fresh job, as a restarted worker would: nothing survives between two.
func (e reconcileEnv) job(t *testing.T) *ReconcileJob {
	t.Helper()
	job, err := NewReconcileJob(ReconcileDeps{
		Ingestor: e.ingestor, Syncer: e.syncer, System: e.units, Candidates: e.candidates, Flags: e.flags,
		Hasher: fakeHasher{}, Now: func() time.Time { return e.now }, Logger: newLogger(e.logs),
	})
	require.NoError(t, err)
	return job
}

func (e reconcileEnv) pulled() []domain.UserID {
	e.source.mu.Lock()
	defer e.source.mu.Unlock()
	return slices.Clone(e.source.calls)
}

// holder stores user as an active pro holder last read at readAt, and makes RC keep
// answering so.
func (e reconcileEnv) holder(user domain.UserID, readAt time.Time) {
	grant := ProGrant{SubscriptionID: "sub-" + string(user)[24:], EndsAt: t0.Add(30 * 24 * time.Hour)}
	e.state.pros[user] = proRow{grant: grant}
	e.state.mirrors[user] = Mirror{UserID: user, State: domain.StateActive, StateAt: readAt}
	e.source.snapshots[user] = snapshotOf(user, readAt, activeSub(grant.SubscriptionID, grant.EndsAt))
}

func fixtureUsers(n int) []domain.UserID {
	users := make([]domain.UserID, n)
	for i := range users {
		users[i] = domain.UserID(fmt.Sprintf("0190f2a4-7c1e-7b3a-9d2e-%012x", 0x100+i))
	}
	return users
}

func TestReconcile_SkipsWhileTheModuleIsOff(t *testing.T) {
	env := newReconcileEnv(t, userA)
	env.flags.on = false
	env.candidates.nearExpiry = []domain.UserID{userA}
	job := env.job(t)

	require.NoError(t, job.Run(t.Context()))

	assert.Empty(t, env.pulled())
	assert.Empty(t, env.candidates.calls)
	assert.Equal(t, "subscriptions_reconcile", job.Name())
	assert.Equal(t, 5*time.Minute, job.Interval())
	assert.Contains(t, env.logs.String(), `"event":"subscriptions_reconcile_heartbeat","module_enabled":false`,
		"the worker is alive even while the module is off: the absence alert stays quiet")
}

func TestReconcile_HeartbeatEveryRun(t *testing.T) {
	env := newReconcileEnv(t)

	require.NoError(t, env.job(t).Run(t.Context()))

	assert.Contains(t, env.logs.String(), `"event":"subscriptions_reconcile_heartbeat","module_enabled":true`)
}

func TestReconcile_RetriesTheBacklog(t *testing.T) {
	env := newReconcileEnv(t, userA)
	env.source.errs[userA] = errors.New("revenuecat upstream returned HTTP 503")
	_, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)
	require.NoError(t, err)
	delete(env.source.errs, userA)
	env.now = env.now.Add(time.Minute)

	require.NoError(t, env.job(t).Run(t.Context()))

	assert.Equal(t, domain.OutcomeProcessed, env.inbox.row("evt-1").Outcome)
	assert.Equal(t, domain.PurposeReconcile, env.source.purposes[1])
	assert.Contains(t, env.logs.String(), `"backlog_oldest_age_seconds":0`, "nothing left pending")
}

// The backlog age metric (M7-4.5) is the oldest event still pending after the run.
func TestReconcile_ReportsTheOldestPendingEventAge(t *testing.T) {
	env := newReconcileEnv(t, userA)
	env.source.errs[userA] = errors.New("revenuecat upstream returned HTTP 503")
	_, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)
	require.NoError(t, err)
	env.now = env.now.Add(20 * time.Minute)

	require.NoError(t, env.job(t).Run(t.Context()))

	assert.Contains(t, env.logs.String(), `"backlog_oldest_age_seconds":1200`)
}

// Minor (D3): the backlog pulls a user once per run however many of their events are
// due, and settles every one of them.
func TestReconcile_BacklogPullsEachUserOncePerRun(t *testing.T) {
	env := newReconcileEnv(t, userA)
	env.source.errs[userA] = errors.New("revenuecat upstream returned HTTP 503")
	for _, id := range []string{"evt-1", "evt-2", "evt-3"} {
		_, err := env.ingestor.IngestEvent(t.Context(), event(id, userA), digest)
		require.NoError(t, err)
	}
	delete(env.source.errs, userA)
	env.now = env.now.Add(time.Minute)
	before := len(env.pulled())

	require.NoError(t, env.job(t).Run(t.Context()))

	assert.Equal(t, []domain.UserID{userA}, env.pulled()[before:])
	for _, id := range []string{"evt-1", "evt-2", "evt-3"} {
		assert.Equal(t, domain.OutcomeProcessed, env.inbox.row(id).Outcome, id)
	}
}

// MAJOR 5: a slow (not down) RevenueCat cannot let the backlog starve the other
// phases: each has its share of the run, and the backlog's cut read is not counted as
// a failed attempt.
func TestReconcile_SlowBacklogLeavesTimeForEveryPhase(t *testing.T) {
	env := newReconcileEnv(t, userA, userB, userC)
	env.source.errs[userA] = errors.New("revenuecat upstream returned HTTP 503")
	_, err := env.ingestor.IngestEvent(t.Context(), event("evt-slow", userA), digest)
	require.NoError(t, err)
	delete(env.source.errs, userA)
	env.now = env.now.Add(time.Minute)
	attempts := env.inbox.row("evt-slow").Attempts
	before := len(env.pulled())
	env.source.block = map[domain.UserID]bool{userA: true}
	env.candidates.nearExpiry = []domain.UserID{userB}
	env.holder(userC, env.now.Add(-25*time.Hour))
	ctx, cancel := context.WithTimeout(t.Context(), 2*time.Second)
	defer cancel()

	require.NoError(t, env.job(t).Run(ctx))

	assert.Equal(t, []domain.UserID{userB, userC}, env.pulled()[before:], "the backlog's read was cut; near-expiry and the sweep still ran")
	assert.Equal(t, attempts, env.inbox.row("evt-slow").Attempts, "a cut read is not a failed attempt")
	assert.Contains(t, env.logs.String(), `"out_of_time":["backlog"]`)
}

// MAJOR 3 / L4: the re-enable pass is bounded by the instant the flag came back ON,
// read from the flag row: a job built after the OFF window still re-reads every
// non-none row not read since.
func TestReconcile_ReenablePassFollowsTheFlagRow(t *testing.T) {
	env := newReconcileEnv(t, userA, userB, userC)
	env.state.mirrors[userA] = Mirror{UserID: userA, State: domain.StateExpired, StateAt: env.now.Add(-3 * time.Hour)}
	env.state.mirrors[userB] = Mirror{UserID: userB, State: domain.StateActive, StateAt: env.now.Add(-time.Minute)}
	env.state.mirrors[userC] = Mirror{UserID: userC, State: domain.StateNone, StateAt: env.now.Add(-5 * time.Hour)}
	env.candidates.enabled, env.candidates.enabledSince = true, env.now.Add(-time.Hour)

	require.NoError(t, env.job(t).Run(t.Context()))
	assert.Equal(t, []domain.UserID{userA}, env.pulled())

	require.NoError(t, env.job(t).Run(t.Context()))
	assert.Equal(t, []domain.UserID{userA}, env.pulled(), "read once: its read is now after the re-enable")
}

// B2: the sweep reads ceil(active/288) stalest holders per run with no cursor in
// memory; rebuilt on every run (a restart each time), it still re-reads every active
// pro holder within 288 runs, and reports what it found changed.
func TestReconcile_SweepCoversEveryHolderAcrossRestarts(t *testing.T) {
	users := fixtureUsers(600) // ceil(600/288) = 3 per run
	env := newReconcileEnv(t, users...)
	for i, user := range users {
		env.holder(user, env.now.Add(-time.Duration(i+1)*time.Minute))
	}
	revoked := users[len(users)-1]                          // the stalest
	env.source.snapshots[revoked] = snapshotOf(revoked, t0) // refunded, revocation lost

	read := map[domain.UserID]bool{}
	for run := 0; run < sweepRunsPerDay && len(read) < len(users); run++ {
		env.now = env.now.Add(ReconcileInterval)
		require.NoError(t, env.job(t).Run(t.Context()))
		for _, user := range env.pulled() {
			read[user] = true
		}
	}

	assert.Len(t, read, len(users), "every holder re-read within a day of runs")
	assert.Equal(t, revoked, env.pulled()[0], "stalest first")
	logs := env.logs.String()
	assert.Contains(t, logs, `"msg":"subscriptions_sweep_mismatch","event":"subscriptions_sweep_mismatch","reason":"pro_revoked"`)
	assert.Contains(t, logs, `"sweep_mismatch":{"pro_revoked":1`)
	assert.NotContains(t, logs, string(revoked))
	for _, p := range env.source.purposes {
		assert.Equal(t, domain.PurposeSweep, p)
	}
}

// N1: a user whose read always fails is retried every pass but moves to the back
// (the attempt is recorded), so it cannot stall the sweep for everyone else; its
// consecutive failures are an alertable event.
func TestReconcile_AlwaysFailingUserDoesNotStallTheSweep(t *testing.T) {
	users := fixtureUsers(600) // ceil(600/288) = 3 per run
	env := newReconcileEnv(t, users...)
	for i, user := range users {
		env.holder(user, env.now.Add(-time.Duration(i+1)*time.Minute))
	}
	broken := users[len(users)-1] // the stalest
	env.source.errs[broken] = errors.New("revenuecat upstream returned HTTP 503")

	read := map[domain.UserID]int{}
	for run := 0; run < sweepRunsPerDay; run++ {
		env.now = env.now.Add(ReconcileInterval)
		require.NoError(t, env.job(t).Run(t.Context()))
	}
	for _, user := range env.pulled() {
		read[user]++
	}

	for _, user := range users {
		assert.Positive(t, read[user], "every holder read within 288 runs")
	}
	assert.GreaterOrEqual(t, read[broken], 2, "the failing user is retried every pass")
	assert.Contains(t, env.logs.String(), `"event":"subscriptions_reconcile_read_failed"`)
	assert.Contains(t, env.logs.String(), `"consecutive_failures":2`)
}

// N1: a failed sweep read is recorded as an attempt: the user goes behind the others
// and is retried on the next pass.
func TestReconcile_FailedSweepReadIsRetriedNextPass(t *testing.T) {
	env := newReconcileEnv(t, userA, userB)
	env.holder(userA, env.now.Add(-30*time.Hour))
	env.holder(userB, env.now.Add(-20*time.Hour))
	env.source.errs[userA] = errors.New("revenuecat upstream returned HTTP 503")

	require.NoError(t, env.job(t).Run(t.Context()))
	delete(env.source.errs, userA)
	for range 2 {
		env.now = env.now.Add(ReconcileInterval)
		require.NoError(t, env.job(t).Run(t.Context()))
	}

	assert.Equal(t, []domain.UserID{userA, userB, userA}, env.pulled())
	assert.Contains(t, env.logs.String(), `"read_failed":{"sweep":1}`)
	assert.Zero(t, env.state.failures[userA], "a successful read resets the count")
}

// The sweep spends only its D8 share: when the share is spent it yields, and the user
// it could not read stays first.
func TestReconcile_SweepYieldsWhenItsShareIsSpent(t *testing.T) {
	env := newReconcileEnv(t, userA)
	env.holder(userA, env.now.Add(-30*time.Hour))
	env.source.errs[userA] = &domain.BudgetSpentError{RetryAfter: time.Second}

	require.NoError(t, env.job(t).Run(t.Context()))

	assert.Contains(t, env.logs.String(), `"budget_spent":["sweep"]`)
	assert.Contains(t, env.logs.String(), `"sweep_lag_seconds":108000`)
	assert.NotContains(t, env.logs.String(), "subscriptions_reconcile_read_failed")
}

func TestPurgeJob_KeepsNinetyDaysOfEventsAndTwoYearsOfAudit(t *testing.T) {
	env := newReconcileEnv(t)
	job, err := NewPurgeJob(PurgeDeps{System: env.units, Purger: env.candidates, Logger: newLogger(env.logs)})
	require.NoError(t, err)

	require.NoError(t, job.Run(t.Context()))

	assert.Equal(t, []string{"events/90", "audit/730"}, env.candidates.purged)
	assert.Equal(t, "revenuecat_events_purge", job.Name())
	assert.Equal(t, 24*time.Hour, job.Interval())
}

func TestSweepPerRun(t *testing.T) {
	for active, want := range map[int]int{0: 0, 1: 1, 288: 1, 289: 2, 28800: 100, 1_000_000: maxSweepBatch} {
		assert.Equal(t, want, sweepPerRun(active), "active %d", active)
	}
}

// seedDue stores one event per user whose inline pull failed, then lets RevenueCat
// answer again and moves the clock past the first retry: every event is due.
func (e reconcileEnv) seedDue(t *testing.T, users []domain.UserID) []string {
	t.Helper()
	ids := make([]string, len(users))
	for n, user := range users {
		ids[n] = fmt.Sprintf("evt-%04d", n)
		e.source.errs[user] = errors.New("revenuecat upstream returned HTTP 503")
		_, err := e.ingestor.IngestEvent(t.Context(), event(ids[n], user), digest)
		require.NoError(t, err)
		delete(e.source.errs, user)
	}
	return ids
}

// k6 (M7-7.2): a burst larger than one page drains in one run while the budget and
// the backlog's time share allow, not 100 events per run.
func TestReconcile_BacklogDrainsPastOnePageInOneRun(t *testing.T) {
	users := fixtureUsers(3*backlogPage + 7)
	env := newReconcileEnv(t, users...)
	ids := env.seedDue(t, users)
	env.now = env.now.Add(time.Minute)
	before := len(env.pulled())

	require.NoError(t, env.job(t).Run(t.Context()))

	assert.Len(t, env.pulled()[before:], len(users), "one pull per user")
	for _, id := range ids {
		require.Equal(t, domain.OutcomeProcessed, env.inbox.row(id).Outcome, id)
	}
	assert.Contains(t, env.logs.String(), fmt.Sprintf(`"processed":%d`, len(users)))
	assert.Contains(t, env.logs.String(), `"backlog_oldest_age_seconds":0`)
}

// A refusal from the shared budget ends the backlog phase cleanly: the refused event
// and everything after it stay due, untouched, for the next run.
func TestReconcile_BudgetRefusalStopsTheBacklogAndLeavesTheRestDue(t *testing.T) {
	users := fixtureUsers(backlogPage + 30)
	env := newReconcileEnv(t, users...)
	ids := env.seedDue(t, users)
	refused := backlogPage + 10
	env.source.errs[users[refused]] = &domain.BudgetSpentError{RetryAfter: time.Minute}
	env.now = env.now.Add(time.Minute)

	require.NoError(t, env.job(t).Run(t.Context()))

	for n, id := range ids {
		row := env.inbox.row(id)
		if n < refused {
			require.Equal(t, domain.OutcomeProcessed, row.Outcome, id)
			continue
		}
		require.False(t, row.Processed, id)
		require.Equal(t, 1, row.Attempts, "%s: a spent share is not an attempt", id)
		require.False(t, row.NextAttemptAt.After(env.now), "%s stays due", id)
	}
	assert.Contains(t, env.logs.String(), `"budget_spent":["backlog"]`)
	assert.Contains(t, env.logs.String(), fmt.Sprintf(`"attempted":%d,"processed":%d`, refused+1, refused))
}
