//go:build integration

package store_test

import (
	"context"
	"database/sql"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

func (e env) workerUnits(t *testing.T) *pgdb.TxManager {
	t.Helper()
	units, err := pgdb.NewTxManager(e.db.Connect(t, pgtest.RoleWorker))
	require.NoError(t, err)
	return units
}

// The worker lists users only through its definers, and the reconcile job writes
// through cc_webhook (ADR-0019 D4).
func TestWorker_CandidatesAndSweepStats(t *testing.T) {
	e := newEnv(t)
	soon := time.Now().Add(time.Hour)
	s := e.syncer(t, source{read: func(_ context.Context, user domain.UserID) (domain.Snapshot, error) {
		return snapshot(user, time.Now(), active("sub-"+string(user)[30:], soon)), nil
	}})
	for _, user := range []domain.UserID{userA, userB} {
		_, err := s.SyncUser(t.Context(), user, domain.PurposeSync)
		require.NoError(t, err)
	}
	units := e.workerUnits(t)
	w := store.NewWorker()

	var nearExpiry, sweepFirst, sweepRest []domain.UserID
	var active int
	var oldest *time.Time
	err := units.System(t.Context(), func(ctx context.Context) error {
		var err error
		if nearExpiry, err = w.Users(ctx, usecase.ModeNearExpiry, 6*time.Hour, "", 10); err != nil {
			return err
		}
		if sweepFirst, err = w.Users(ctx, usecase.ModeSweep, 0, "", 1); err != nil {
			return err
		}
		if sweepRest, err = w.Users(ctx, usecase.ModeSweep, 0, sweepFirst[0], 10); err != nil {
			return err
		}
		active, oldest, err = w.SweepStats(ctx)
		return err
	})
	require.NoError(t, err)

	assert.ElementsMatch(t, []domain.UserID{userA, userB}, nearExpiry)
	assert.Equal(t, []domain.UserID{userA}, sweepFirst)
	assert.Equal(t, []domain.UserID{userB}, sweepRest, "keyset cursor over user_id")
	assert.Equal(t, 2, active)
	require.NotNil(t, oldest)
	assert.WithinDuration(t, time.Now(), *oldest, time.Minute)
}

func TestWorker_PurgeHonoursTheRetention(t *testing.T) {
	e := newEnv(t)
	s := e.syncer(t, source{read: func(context.Context, domain.UserID) (domain.Snapshot, error) {
		return snapshot(userA, time.Now()), nil
	}})
	i := e.ingestor(t, s, time.Now)
	_, err := i.IngestEvent(t.Context(), renewal("evt-old", userA, t0), [32]byte{1})
	require.NoError(t, err)
	_, err = i.IngestEvent(t.Context(), renewal("evt-new", userA, t0), [32]byte{2})
	require.NoError(t, err)
	owner := e.db.Connect(t, pgtest.RoleOwner)
	ageEvent(t, owner, "evt-old", 91*24*time.Hour)

	var events, audit int
	err = e.workerUnits(t).System(t.Context(), func(ctx context.Context) error {
		var err error
		if events, err = store.NewWorker().PurgeEvents(ctx, 90); err != nil {
			return err
		}
		audit, err = store.NewWorker().PurgeAudit(ctx, 730)
		return err
	})
	require.NoError(t, err)

	assert.Equal(t, 1, events)
	assert.Zero(t, audit)
	var left []string
	rows, err := e.webhook.QueryContext(t.Context(), `SELECT event_id FROM revenuecat_events ORDER BY 1`)
	require.NoError(t, err)
	defer func() { _ = rows.Close() }()
	for rows.Next() {
		var id string
		require.NoError(t, rows.Scan(&id))
		left = append(left, id)
	}
	assert.Equal(t, []string{"evt-new"}, left)
}

// ageEvent moves an inbox row's received_at back by age, as cc_owner (FORCE RLS on
// the inbox has no owner policy, so the fixture lifts it in one transaction).
func ageEvent(t *testing.T, owner *sql.DB, id string, age time.Duration) {
	t.Helper()
	tx, err := owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback() }()
	_, err = tx.ExecContext(t.Context(), `ALTER TABLE revenuecat_events NO FORCE ROW LEVEL SECURITY`)
	require.NoError(t, err)
	res, err := tx.ExecContext(t.Context(), `UPDATE revenuecat_events SET received_at = received_at - $2::interval WHERE event_id = $1`,
		id, age.String())
	require.NoError(t, err)
	n, err := res.RowsAffected()
	require.NoError(t, err)
	require.EqualValues(t, 1, n)
	_, err = tx.ExecContext(t.Context(), `ALTER TABLE revenuecat_events FORCE ROW LEVEL SECURITY`)
	require.NoError(t, err)
	require.NoError(t, tx.Commit())
}
