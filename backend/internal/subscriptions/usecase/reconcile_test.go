package usecase

import (
	"context"
	"errors"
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
	after domain.UserID
	limit int
}

// fakeCandidates is the cc_worker definers over a fixed user list per mode.
type fakeCandidates struct {
	mu     sync.Mutex
	users  map[CandidateMode][]domain.UserID
	active int
	oldest *time.Time
	calls  []candidateCall
	purged []string
}

func (f *fakeCandidates) Users(ctx context.Context, mode CandidateMode, _ time.Duration, after domain.UserID, limit int) ([]domain.UserID, error) {
	if u, ok := inUnit(ctx); !ok || !u.system {
		return nil, errors.New("fake candidates: outside a System unit of work")
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	f.calls = append(f.calls, candidateCall{mode, after, limit})
	var out []domain.UserID
	for _, id := range f.users[mode] {
		if (after == "" || id > after) && len(out) < limit {
			out = append(out, id)
		}
	}
	return out, nil
}

func (f *fakeCandidates) SweepStats(context.Context) (int, *time.Time, error) {
	return f.active, f.oldest, nil
}

func (f *fakeCandidates) PurgeEvents(_ context.Context, days int) (int, error) {
	f.purged = append(f.purged, "events/"+itoa(days))
	return 3, nil
}

func (f *fakeCandidates) PurgeAudit(_ context.Context, days int) (int, error) {
	f.purged = append(f.purged, "audit/"+itoa(days))
	return 1, nil
}

func itoa(n int) string {
	return string(rune('0'+n/100%10)) + string(rune('0'+n/10%10)) + string(rune('0'+n%10))
}

type fakeFlags struct{ on bool }

func (f *fakeFlags) Enabled(context.Context, string) bool { return f.on }

type reconcileEnv struct {
	*ingestEnv
	candidates *fakeCandidates
	flags      *fakeFlags
	job        *ReconcileJob
}

func newReconcileEnv(t *testing.T, users ...domain.UserID) reconcileEnv {
	ing := newIngestEnv(t, users...)
	env := reconcileEnv{ingestEnv: ing, candidates: &fakeCandidates{users: map[CandidateMode][]domain.UserID{}}, flags: &fakeFlags{on: true}}
	job, err := NewReconcileJob(ReconcileDeps{
		Ingestor: ing.ingestor, Syncer: ing.syncer, System: ing.units, Candidates: env.candidates, Flags: env.flags,
		Hasher: fakeHasher{}, Now: func() time.Time { return ing.now }, Logger: newLogger(ing.logs),
	})
	require.NoError(t, err)
	env.job = job
	return env
}

func (e reconcileEnv) pulled() []domain.UserID {
	e.source.mu.Lock()
	defer e.source.mu.Unlock()
	return slices.Clone(e.source.calls)
}

func TestReconcile_SkipsWhileTheModuleIsOff(t *testing.T) {
	env := newReconcileEnv(t, userA)
	env.flags.on = false
	env.candidates.users[ModeNearExpiry] = []domain.UserID{userA}

	require.NoError(t, env.job.Run(t.Context()))

	assert.Empty(t, env.pulled())
	assert.Empty(t, env.candidates.calls)
	assert.Equal(t, "subscriptions_reconcile", env.job.Name())
	assert.Equal(t, 5*time.Minute, env.job.Interval())
}

func TestReconcile_RetriesTheBacklog(t *testing.T) {
	env := newReconcileEnv(t, userA)
	env.source.errs[userA] = errors.New("revenuecat upstream returned HTTP 503")
	_, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)
	require.NoError(t, err)
	delete(env.source.errs, userA)
	env.now = env.now.Add(time.Minute)

	require.NoError(t, env.job.Run(t.Context()))

	assert.Equal(t, domain.OutcomeProcessed, env.inbox.row("evt-1").Outcome)
	assert.Equal(t, domain.PurposeReconcile, env.source.purposes[1])
}

// Near-expiry re-reads: a user pulled within the last hour is not pulled again (a
// renewal webhook may be late; RC need not be polled every 5 minutes for it).
func TestReconcile_NearExpiryRereadsOncePerHour(t *testing.T) {
	env := newReconcileEnv(t, userA, userB)
	env.candidates.users[ModeNearExpiry] = []domain.UserID{userA, userB}

	require.NoError(t, env.job.Run(t.Context()))
	assert.Equal(t, []domain.UserID{userA, userB}, env.pulled())

	env.now = env.now.Add(5 * time.Minute)
	require.NoError(t, env.job.Run(t.Context()))
	assert.Len(t, env.pulled(), 2, "not again within the hour")

	env.now = env.now.Add(time.Hour)
	require.NoError(t, env.job.Run(t.Context()))
	assert.Len(t, env.pulled(), 4)
}

// After the flag goes OFF then ON, every non-none row is re-read once (D1: events
// were refused with 404 while OFF).
func TestReconcile_ReenableSweepAfterTheFlagComesBack(t *testing.T) {
	env := newReconcileEnv(t, userA, userB, userC)
	env.candidates.users[ModeReenable] = []domain.UserID{userA, userB, userC}
	require.NoError(t, env.job.Run(t.Context()))
	assert.Empty(t, env.pulled(), "no re-enable sweep on the first run: no OFF was observed")

	env.flags.on = false
	require.NoError(t, env.job.Run(t.Context()))
	env.flags.on = true
	env.job.reenableBatch = 2
	require.NoError(t, env.job.Run(t.Context()))
	assert.Equal(t, []domain.UserID{userA, userB}, env.pulled())
	require.NoError(t, env.job.Run(t.Context()))
	assert.Equal(t, []domain.UserID{userA, userB, userC}, env.pulled())
	require.NoError(t, env.job.Run(t.Context()))
	assert.Len(t, env.pulled(), 3, "done: once")
}

// The daily sweep reads ceil(active/288) users per run along a user_id cursor that
// wraps, and reports each changed decision as a mismatch.
func TestReconcile_DailySweepPacesAndReportsMismatches(t *testing.T) {
	env := newReconcileEnv(t, userA, userB, userC)
	env.candidates.users[ModeSweep] = []domain.UserID{userA, userB, userC}
	env.candidates.active = 300 // ceil(300/288) = 2 per run
	oldest := env.now.Add(-30 * time.Hour)
	env.candidates.oldest = &oldest
	env.state.pros[userA] = proRow{grant: ProGrant{SubscriptionID: "sub-a", EndsAt: t0.Add(time.Hour)}}
	env.state.mirrors[userA] = Mirror{UserID: userA, State: domain.StateActive, StateAt: t0.Add(-time.Hour)}
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Minute)) // refunded, revocation lost

	require.NoError(t, env.job.Run(t.Context()))

	assert.Equal(t, []domain.UserID{userA, userB}, env.pulled())
	assert.Equal(t, candidateCall{ModeSweep, "", 2}, env.candidates.calls[len(env.candidates.calls)-1])
	logs := env.logs.String()
	assert.Contains(t, logs, `"msg":"subscriptions_sweep_mismatch","reason":"pro_revoked"`)
	assert.Contains(t, logs, `"msg":"subscriptions_sweep_lag","lag_seconds":108000`)
	assert.NotContains(t, logs, string(userA))
	for _, p := range env.source.purposes {
		assert.Equal(t, domain.PurposeSweep, p)
	}

	require.NoError(t, env.job.Run(t.Context()))
	assert.Equal(t, []domain.UserID{userA, userB, userC}, env.pulled(), "the cursor continues")
	assert.Equal(t, candidateCall{ModeSweep, userB, 2}, env.candidates.calls[len(env.candidates.calls)-1])
	require.NoError(t, env.job.Run(t.Context()))
	assert.Equal(t, candidateCall{ModeSweep, "", 2}, env.candidates.calls[len(env.candidates.calls)-1], "and wraps")
}

// The sweep spends at most its D8 share: when the share is spent it yields and the
// cursor stays on the user it could not read.
func TestReconcile_SweepYieldsWhenItsShareIsSpent(t *testing.T) {
	env := newReconcileEnv(t, userA, userB)
	env.candidates.users[ModeSweep] = []domain.UserID{userA, userB}
	env.candidates.active = 600
	env.source.errs[userB] = &domain.BudgetSpentError{RetryAfter: time.Second}

	require.NoError(t, env.job.Run(t.Context()))
	assert.Contains(t, env.logs.String(), "subscriptions_sweep_yield")

	delete(env.source.errs, userB)
	require.NoError(t, env.job.Run(t.Context()))
	assert.Equal(t, candidateCall{ModeSweep, userA, 3}, env.candidates.calls[len(env.candidates.calls)-1], "resumes at B")
}

func TestPurgeJob_KeepsNinetyDaysOfEventsAndTwoYearsOfAudit(t *testing.T) {
	env := newReconcileEnv(t)
	job, err := NewPurgeJob(PurgeDeps{System: env.units, Purger: env.candidates, Logger: newLogger(env.logs)})
	require.NoError(t, err)

	require.NoError(t, job.Run(t.Context()))

	assert.Equal(t, []string{"events/090", "audit/730"}, env.candidates.purged)
	assert.Equal(t, "revenuecat_events_purge", job.Name())
	assert.Equal(t, 24*time.Hour, job.Interval())
}

func TestSweepPerRun(t *testing.T) {
	for active, want := range map[int]int{0: 0, 1: 1, 288: 1, 289: 2, 28800: 100, 1_000_000: maxSweepBatch} {
		assert.Equal(t, want, sweepPerRun(active), "active %d", active)
	}
}
