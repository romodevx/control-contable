//go:build integration

package store_test

import (
	"context"
	"database/sql"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

// More fixture users for the candidate lists (A and B come from newEnv).
const (
	userC = domain.UserID("0199d4a2-0000-7000-8000-000000073a0c")
	userD = domain.UserID("0199d4a2-0000-7000-8000-000000073a0d")
	userE = domain.UserID("0199d4a2-0000-7000-8000-000000073a0e")
	userF = domain.UserID("0199d4a2-0000-7000-8000-000000073a0f")
)

func (e env) register(t *testing.T, users ...domain.UserID) {
	t.Helper()
	app := e.db.Connect(t, pgtest.RoleApp)
	for _, user := range users {
		require.NoError(t, pgtest.AsUser(t.Context(), app, string(user), func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), registerSQL, string(user))
			return err
		}))
	}
}

// mirrorRow is a subscriptions row as a test wants it after a sync.
type mirrorRow struct {
	state     string
	expiresIn time.Duration
	willRenew bool
	readAgo   time.Duration // zero: never fully read (NULL)
	pro       bool
}

// seed stores each user's row through a real sync (so grants and CHECKs hold), then
// sets the read and expiry instants the test needs, as cc_webhook.
func (e env) seed(t *testing.T, rows map[domain.UserID]mirrorRow) {
	t.Helper()
	s := e.syncer(t, source{read: func(_ context.Context, user domain.UserID) (domain.Snapshot, error) {
		var subs []domain.Subscription
		if rows[user].pro {
			subs = append(subs, active("sub-"+string(user)[30:], time.Now().Add(30*24*time.Hour)))
		}
		return snapshot(user, time.Now(), subs...), nil
	}})
	for user, row := range rows {
		_, err := s.SyncUser(t.Context(), user, domain.PurposeSync)
		require.NoError(t, err)
		var readAt any
		if row.readAgo != 0 {
			readAt = time.Now().Add(-row.readAgo)
		}
		require.NoError(t, pgtest.AsUser(t.Context(), e.webhook, string(user), func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), `UPDATE subscriptions SET state = $2, expires_at = now() + make_interval(secs => $3),
will_renew = $4, last_full_read_at = $5, last_attempt_at = $5 WHERE user_id = $1`, string(user), row.state, row.expiresIn.Seconds(), row.willRenew, readAt)
			return err
		}))
	}
}

func (e env) candidates(t *testing.T, mode usecase.CandidateMode, since time.Time, limit int) []domain.UserID {
	t.Helper()
	var users []domain.UserID
	require.NoError(t, e.workerUnits(t).System(t.Context(), func(ctx context.Context) error {
		var err error
		users, err = store.NewWorker().Users(ctx, mode, 6*time.Hour, since, limit)
		return err
	}))
	return users
}

// B2: the sweep reads the stalest active pro holders first, from the database alone,
// so a restarted worker loses nothing and a failed read stays at the head.
func TestCandidates_SweepIsStalestFirst(t *testing.T) {
	e := newEnv(t)
	e.register(t, userC, userD, userE)
	e.seed(t, map[domain.UserID]mirrorRow{
		userA: {state: "active", expiresIn: 720 * time.Hour, readAgo: 20 * time.Hour, pro: true},
		userB: {state: "active", expiresIn: 720 * time.Hour, readAgo: time.Hour, pro: true},
		userC: {state: "active", expiresIn: 720 * time.Hour, readAgo: 30 * time.Hour, pro: true},
		userD: {state: "active", expiresIn: 720 * time.Hour, pro: true},               // never fully read
		userE: {state: "active", expiresIn: 720 * time.Hour, readAgo: 40 * time.Hour}, // no pro
	})

	assert.Equal(t, []domain.UserID{userD, userC, userA}, e.candidates(t, usecase.ModeSweep, time.Time{}, 3))
	assert.Equal(t, []domain.UserID{userD, userC, userA, userB}, e.candidates(t, usecase.ModeSweep, time.Time{}, 10))
}

// Security review M7 L1: a grace-period holder keeps pro until the grace deadline (up
// to 30 days out), past the near-expiry horizon, so the sweep re-reads it too: a
// refund whose every delivery is lost revokes within a day. Pacing and lag count it.
func TestCandidates_SweepIncludesGraceHolders(t *testing.T) {
	e := newEnv(t)
	e.register(t, userC, userD)
	e.seed(t, map[domain.UserID]mirrorRow{
		userA: {state: "active", expiresIn: 720 * time.Hour, readAgo: 20 * time.Hour, pro: true},
		userB: {state: "grace_period", expiresIn: 240 * time.Hour, readAgo: 30 * time.Hour, pro: true},
		userC: {state: "billing_retry", expiresIn: 240 * time.Hour, readAgo: 40 * time.Hour}, // no access, no pro
		userD: {state: "grace_period", expiresIn: 240 * time.Hour, readAgo: 50 * time.Hour},  // pro already gone
	})

	assert.Equal(t, []domain.UserID{userB, userA}, e.candidates(t, usecase.ModeSweep, time.Time{}, 10))

	var holders int
	var oldest *time.Time
	require.NoError(t, e.workerUnits(t).System(t.Context(), func(ctx context.Context) error {
		var err error
		holders, oldest, err = store.NewWorker().SweepStats(ctx)
		return err
	}))
	assert.Equal(t, 2, holders, "the sweep paces itself on every pro holder")
	require.NotNil(t, oldest)
	assert.WithinDuration(t, time.Now().Add(-30*time.Hour), *oldest, time.Minute, "the grace holder's read is the lag")
}

// N1: a failed read is recorded as an attempt; the user moves behind every other
// holder (still listed, so it is retried each pass), its failures count up, and a
// stored read resets them.
func TestCandidates_FailedAttemptMovesTheUserBack(t *testing.T) {
	e := newEnv(t)
	e.register(t, userC)
	e.seed(t, map[domain.UserID]mirrorRow{
		userA: {state: "active", expiresIn: 720 * time.Hour, readAgo: 30 * time.Hour, pro: true},
		userB: {state: "active", expiresIn: 720 * time.Hour, readAgo: 20 * time.Hour, pro: true},
		userC: {state: "active", expiresIn: 720 * time.Hour, readAgo: 10 * time.Hour, pro: true},
	})
	require.Equal(t, userA, e.candidates(t, usecase.ModeSweep, time.Time{}, 3)[0])

	mark := func() int {
		var n int
		require.NoError(t, e.units.ReadWrite(t.Context(), string(userA), func(ctx context.Context) error {
			var err error
			n, err = store.NewState().MarkAttempt(ctx, userA, time.Now())
			return err
		}))
		return n
	}
	assert.Equal(t, 1, mark())
	assert.Equal(t, 2, mark())

	assert.Equal(t, []domain.UserID{userB, userC, userA}, e.candidates(t, usecase.ModeSweep, time.Time{}, 3))
	var failures int
	require.NoError(t, pgtest.AsUser(t.Context(), e.webhook, string(userA), func(tx *sql.Tx) error {
		return tx.QueryRowContext(t.Context(), `SELECT read_failures FROM subscriptions WHERE user_id = $1`, string(userA)).Scan(&failures)
	}))
	assert.Equal(t, 2, failures)

	e.seed(t, map[domain.UserID]mirrorRow{userA: {state: "active", expiresIn: 720 * time.Hour, readAgo: time.Minute, pro: true}})
	require.NoError(t, pgtest.AsUser(t.Context(), e.webhook, string(userA), func(tx *sql.Tx) error {
		return tx.QueryRowContext(t.Context(), `SELECT read_failures FROM subscriptions WHERE user_id = $1`, string(userA)).Scan(&failures)
	}))
	assert.Zero(t, failures, "a stored read resets the count")
}

// L1 / MAJOR 3: near-expiry lists access ending within the horizon or ended within the
// last 24 h while renewing, skips rows read within the hour, stalest first; old
// billing-retry rows can no longer fill the batch.
func TestCandidates_NearExpiryWindow(t *testing.T) {
	e := newEnv(t)
	e.register(t, userC, userD, userE, userF)
	e.seed(t, map[domain.UserID]mirrorRow{
		userA: {state: "active", expiresIn: time.Hour, willRenew: true, readAgo: 2 * time.Hour, pro: true},
		userB: {state: "active", expiresIn: time.Hour, willRenew: true, readAgo: 10 * time.Minute, pro: true}, // read recently
		userC: {state: "billing_retry", expiresIn: -48 * time.Hour, willRenew: true, readAgo: 5 * time.Hour},  // too old
		userD: {state: "grace_period", expiresIn: -2 * time.Hour, willRenew: true, readAgo: 3 * time.Hour},
		userE: {state: "active", expiresIn: 10 * time.Hour, willRenew: true, readAgo: 9 * time.Hour, pro: true}, // beyond the horizon
		userF: {state: "active", expiresIn: -2 * time.Hour, readAgo: 9 * time.Hour, pro: true},                  // ended, not renewing
	})

	assert.Equal(t, []domain.UserID{userD, userA}, e.candidates(t, usecase.ModeNearExpiry, time.Time{}, 10))
}

// L4 / MAJOR 3: the re-enable pass lists every non-none row not fully read since the
// flag came back ON, from the database alone.
func TestCandidates_ReenableSince(t *testing.T) {
	e := newEnv(t)
	e.register(t, userC, userD)
	e.seed(t, map[domain.UserID]mirrorRow{
		userA: {state: "expired", expiresIn: -72 * time.Hour, readAgo: 3 * time.Hour},
		userB: {state: "active", expiresIn: 720 * time.Hour, readAgo: 10 * time.Minute, pro: true},
		userC: {state: "active", expiresIn: 720 * time.Hour, pro: true},
		userD: {state: "billing_retry", expiresIn: -time.Hour, willRenew: true, readAgo: 2 * time.Hour},
	})

	since := time.Now().Add(-time.Hour)
	assert.Equal(t, []domain.UserID{userC, userA, userD}, e.candidates(t, usecase.ModeReenable, since, 10))
}

func TestCandidates_EnabledSince(t *testing.T) {
	e := newEnv(t)
	owner := e.db.Connect(t, pgtest.RoleOwner)
	enabledSince := func() (time.Time, bool) {
		var at time.Time
		var on bool
		require.NoError(t, e.workerUnits(t).System(t.Context(), func(ctx context.Context) error {
			var err error
			at, on, err = store.NewWorker().EnabledSince(ctx, "module_subscriptions")
			return err
		}))
		return at, on
	}
	_, err := owner.ExecContext(t.Context(), `UPDATE feature_flags SET enabled = false WHERE key = 'module_subscriptions'`)
	require.NoError(t, err)
	_, on := enabledSince()
	assert.False(t, on)

	_, err = owner.ExecContext(t.Context(), `UPDATE feature_flags SET enabled = true WHERE key = 'module_subscriptions'`)
	require.NoError(t, err)
	at, on := enabledSince()
	assert.True(t, on)
	assert.WithinDuration(t, time.Now(), at, time.Minute)
}

// The candidate queries are index-backed (EXPLAIN with sequential scans disabled, as
// a fixture-sized table would otherwise be seq-scanned whatever the indexes). The
// statements are the definer's bodies, planned as the definer;, kept in step with the migration by the
// candidate tests above.
func TestCandidates_QueriesAreIndexBacked(t *testing.T) {
	e := newEnv(t)
	owner := e.db.Connect(t, pgtest.RoleOwner)
	for name, tc := range map[string]struct{ query, index string }{
		"sweep": {`SELECT s.user_id FROM subscriptions s WHERE s.state IN ('active','grace_period')
  AND EXISTS (SELECT 1 FROM entitlements e WHERE e.user_id = s.user_id AND e.kind = 'pro')
  ORDER BY s.last_attempt_at NULLS FIRST, s.user_id LIMIT 10`, "subscriptions_attempt_holder_idx"},
		"near_expiry": {`SELECT s.user_id FROM subscriptions s
 WHERE s.state IN ('active','grace_period','billing_retry')
   AND s.expires_at BETWEEN now() - interval '24 hours' AND now() + interval '6 hours'
   AND (s.expires_at > now() OR s.will_renew)
   AND (s.last_attempt_at IS NULL OR s.last_attempt_at < now() - interval '1 hour')
 ORDER BY s.last_attempt_at NULLS FIRST, s.user_id LIMIT 200`, "subscriptions_reconcile_idx"},
	} {
		t.Run(name, func(t *testing.T) {
			tx, err := owner.BeginTx(t.Context(), nil)
			require.NoError(t, err)
			defer func() { _ = tx.Rollback() }()
			// As the definer that runs these statements: its RLS policies, not the
			// owner's deny-all, shape the plan.
			_, err = tx.ExecContext(t.Context(), `SET LOCAL enable_seqscan = off; SET LOCAL ROLE cc_worker_definer`)
			require.NoError(t, err)
			rows, err := tx.QueryContext(t.Context(), "EXPLAIN "+tc.query)
			require.NoError(t, err)
			defer func() { _ = rows.Close() }()
			var plan []string
			for rows.Next() {
				var line string
				require.NoError(t, rows.Scan(&line))
				plan = append(plan, line)
			}
			require.NoError(t, rows.Err())
			t.Log(strings.Join(plan, "\n"))
			assert.Contains(t, strings.Join(plan, "\n"), tc.index)
		})
	}
}
