//go:build integration

package store_test

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"maps"
	"slices"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/sync/errgroup"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

func (e env) ingestor(t *testing.T, s *usecase.Syncer, now func() time.Time) *usecase.Ingestor {
	t.Helper()
	i, err := usecase.NewIngestor(usecase.IngestDeps{
		Syncer: s, Units: e.units, System: e.units, State: store.NewState(),
		Inbox: store.NewInbox(), AcceptedEnvironments: []string{"SANDBOX", "PRODUCTION"},
		Now: now, Jitter: func() float64 { return 0.5 },
	})
	require.NoError(t, err)
	return i
}

func renewal(id string, user domain.UserID, at time.Time) usecase.EventInput {
	product, cancel := "cc_pro_monthly", "UNSUBSCRIBE"
	return usecase.EventInput{
		ID: id, Type: "RENEWAL", Environment: "PRODUCTION", AppUserID: string(user), Aliases: []string{string(user)},
		EventTimestampMs: at.UnixMilli(), ProductID: &product, CancelReason: &cancel, EntitlementIDs: []string{"pro"},
	}
}

type inboxRow struct {
	projection map[string]any
	digest     []byte
	outcome    *string
	processed  bool
	attempts   int
	users      string
}

// inboxRow reads one event as cc_webhook (its only reader).
func (e env) inboxRow(t *testing.T, id string) inboxRow {
	t.Helper()
	var r inboxRow
	var projection []byte
	err := e.webhook.QueryRowContext(t.Context(), `SELECT projection, body_sha256, outcome, processed_at IS NOT NULL, attempts,
  array_to_string(user_ids, ',') FROM revenuecat_events WHERE event_id = $1`, id).
		Scan(&projection, &r.digest, &r.outcome, &r.processed, &r.attempts, &r.users)
	require.NoError(t, err)
	require.NoError(t, json.Unmarshal(projection, &r.projection))
	return r
}

// Storage minimization (ADR-0019 D4): the allowlisted projection and the digest of
// the verified bytes, never the raw body.
func TestIngest_StoresOnlyTheProjectionAndTheDigest(t *testing.T) {
	e := newEnv(t)
	s := e.syncer(t, source{read: func(context.Context, domain.UserID) (domain.Snapshot, error) {
		return snapshot(userA, time.Now(), active("sub-1", t0.Add(time.Hour))), nil
	}})
	raw := []byte(`{"event":{"id":"evt-1","subscriber_attributes":{"$email":{"value":"x"}},"price":99}}`)
	sum := sha256.Sum256(raw)

	result, err := e.ingestor(t, s, time.Now).IngestEvent(t.Context(), renewal("evt-1", userA, t0), sum)

	require.NoError(t, err)
	assert.Equal(t, domain.OutcomeProcessed, result.Outcome)
	row := e.inboxRow(t, "evt-1")
	assert.Equal(t, sum[:], row.digest)
	assert.ElementsMatch(t,
		[]string{"id", "type", "environment", "app_user_id", "aliases", "event_timestamp_ms", "product_id", "cancel_reason", "entitlement_ids"},
		slices.Collect(maps.Keys(row.projection)))
	assert.True(t, row.processed)
	assert.Equal(t, "processed", *row.outcome)
	assert.Equal(t, string(userA), row.users)

	var columns []string
	rows, err := e.webhook.QueryContext(t.Context(),
		`SELECT column_name FROM information_schema.columns WHERE table_name = 'revenuecat_events' ORDER BY 1`)
	require.NoError(t, err)
	defer func() { _ = rows.Close() }()
	for rows.Next() {
		var c string
		require.NoError(t, rows.Scan(&c))
		columns = append(columns, c)
	}
	assert.NotContains(t, columns, "body", "no raw body column")
	assert.NotContains(t, columns, "payload")
}

func TestIngest_DuplicateEventIsStoredOnce(t *testing.T) {
	e := newEnv(t)
	var reads atomic.Int32
	s := e.syncer(t, source{read: func(context.Context, domain.UserID) (domain.Snapshot, error) {
		reads.Add(1)
		return snapshot(userA, time.Now()), nil
	}})
	i := e.ingestor(t, s, time.Now)

	var g errgroup.Group
	results := make([]usecase.IngestResult, 10)
	for n := range results {
		g.Go(func() error {
			var err error
			results[n], err = i.IngestEvent(t.Context(), renewal("evt-1", userA, t0), [32]byte{1})
			return err
		})
	}
	require.NoError(t, g.Wait())

	stored := 0
	for _, r := range results {
		if r.Stored {
			stored++
		}
	}
	assert.Equal(t, 1, stored, "only the inserting request processes the event")
	assert.Equal(t, int32(1), reads.Load())
}

// D6: RevenueCat down → the event is stored with a retry; the backlog run processes
// it once RC is back.
func TestIngest_UpstreamDownThenBacklogRecovers(t *testing.T) {
	e := newEnv(t)
	var down atomic.Bool
	down.Store(true)
	s := e.syncer(t, source{read: func(context.Context, domain.UserID) (domain.Snapshot, error) {
		if down.Load() {
			return domain.Snapshot{}, fmt.Errorf("revenuecat upstream returned HTTP 503")
		}
		return snapshot(userA, time.Now(), active("sub-1", time.Now().Add(time.Hour))), nil
	}})
	now := time.Now()
	clock := func() time.Time { return now }
	i := e.ingestor(t, s, clock)

	result, err := i.IngestEvent(t.Context(), renewal("evt-1", userA, t0), [32]byte{1})
	require.NoError(t, err)
	assert.Equal(t, domain.OutcomeFailedUpstream, result.Outcome)
	row := e.inboxRow(t, "evt-1")
	assert.False(t, row.processed)
	assert.Equal(t, 1, row.attempts)

	now = now.Add(time.Minute)
	age, err := i.BacklogAge(t.Context())
	require.NoError(t, err)
	assert.InDelta(t, time.Minute, age, float64(5*time.Second), "the pending event's age (the backlog metric)")

	down.Store(false)
	now = now.Add(time.Minute)
	report, err := i.ProcessDue(t.Context(), domain.PurposeReconcile, 10)
	require.NoError(t, err)
	assert.Equal(t, usecase.DueReport{Attempted: 1, Processed: 1}, report)
	age, err = i.BacklogAge(t.Context())
	require.NoError(t, err)
	assert.Zero(t, age, "an empty backlog has no age")
	assert.Equal(t, "processed", *e.inboxRow(t, "evt-1").outcome)
	assert.True(t, e.read(t, userA).holds)
}

// Fifty concurrent writers mixing webhook events and app syncs for one user: the
// stored state is exactly the newest sent read, and every event has an outcome.
func TestIngest_FiftyParallelSyncsAndEvents(t *testing.T) {
	e := newEnv(t)
	const writers = 50
	var seq atomic.Int64
	s := e.syncer(t, source{read: func(context.Context, domain.UserID) (domain.Snapshot, error) {
		n := seq.Add(1)
		readAt := t0.Add(time.Duration(n) * time.Millisecond)
		time.Sleep(time.Duration((writers-n)%5) * time.Millisecond)
		if n%3 == 0 {
			return snapshot(userA, readAt), nil
		}
		return snapshot(userA, readAt, active("sub-1", t0.Add(time.Hour))), nil
	}})
	i := e.ingestor(t, s, time.Now)

	var g errgroup.Group
	for n := range writers {
		g.Go(func() error {
			if n%2 == 0 {
				_, err := s.SyncUser(t.Context(), userA, domain.PurposeSync)
				return err
			}
			id := fmt.Sprintf("evt-%02d", n)
			_, err := i.IngestEvent(t.Context(), renewal(id, userA, t0.Add(-time.Hour)), sha256.Sum256([]byte(id)))
			return err
		})
	}
	require.NoError(t, g.Wait())

	last := seq.Load()
	got := e.read(t, userA)
	assert.True(t, got.stateAt.Equal(t0.Add(time.Duration(last)*time.Millisecond)), "the newest sent read won")
	assert.Equal(t, last%3 != 0, got.holds)
	var unfinished int
	require.NoError(t, e.webhook.QueryRowContext(t.Context(),
		`SELECT count(*) FROM revenuecat_events WHERE processed_at IS NULL`).Scan(&unfinished))
	assert.Zero(t, unfinished, "every event has an outcome (processed or superseded)")
}

// A projection the F5 CHECK refuses is an invalid event (400), not an outage (503).
func TestInbox_CheckViolationIsAnInvalidEvent(t *testing.T) {
	e := newEnv(t)
	err := e.units.System(t.Context(), func(ctx context.Context) error {
		_, err := store.NewInbox().Insert(ctx, usecase.InboxRecord{
			EventID: "evt-bad", Type: "RENEWAL", Environment: "SANDBOX", AppUserID: string(userA), EventAt: t0,
			Projection: []byte(`{"subscriber_attributes":{}}`), ReceivedAt: t0, NextAttemptAt: t0,
		})
		return err
	})
	require.ErrorIs(t, err, usecase.ErrInvalidEvent)
}

func TestInbox_IsServiceOnly(t *testing.T) {
	e := newEnv(t)
	app := e.db.Connect(t, pgtest.RoleApp)
	_, err := app.ExecContext(t.Context(), `SELECT count(*) FROM revenuecat_events`)
	require.Error(t, err, "cc_app cannot read the inbox")
}
