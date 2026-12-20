package usecase

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

// fakeInbox is revenuecat_events: insert-once rows, outcomes and the retry schedule.
type fakeInbox struct {
	mu        sync.Mutex
	rows      map[string]*InboxRow
	insertErr error
}

func newFakeInbox() *fakeInbox { return &fakeInbox{rows: map[string]*InboxRow{}} }

func (f *fakeInbox) system(ctx context.Context) error {
	if u, ok := inUnit(ctx); !ok || !u.system {
		return errors.New("fake inbox: outside a System unit of work")
	}
	return nil
}

func (f *fakeInbox) Insert(ctx context.Context, rec InboxRecord) (bool, error) {
	if err := f.system(ctx); err != nil {
		return false, err
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.insertErr != nil {
		return false, f.insertErr
	}
	if _, ok := f.rows[rec.EventID]; ok {
		return false, nil
	}
	f.rows[rec.EventID] = &InboxRow{InboxRecord: rec}
	return true, nil
}

func (f *fakeInbox) Finish(ctx context.Context, id string, outcome domain.EventOutcome, users []domain.UserID) error {
	if err := f.system(ctx); err != nil {
		return err
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	row := f.rows[id]
	row.Outcome, row.UserIDs, row.Processed = outcome, users, true
	row.NextAttemptAt = time.Time{}
	return nil
}

func (f *fakeInbox) Retry(ctx context.Context, id string, attempts int, next time.Time, users []domain.UserID) error {
	if err := f.system(ctx); err != nil {
		return err
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	row := f.rows[id]
	row.Outcome, row.Attempts, row.NextAttemptAt, row.UserIDs = domain.OutcomeFailedUpstream, attempts, next, users
	return nil
}

func (f *fakeInbox) Due(ctx context.Context, now time.Time, limit int) ([]InboxRow, error) {
	if err := f.system(ctx); err != nil {
		return nil, err
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	var due []InboxRow
	for _, id := range slices.Sorted(maps.Keys(f.rows)) {
		row := f.rows[id]
		if !row.Processed && !row.NextAttemptAt.After(now) && len(due) < limit {
			due = append(due, *row)
		}
	}
	return due, nil
}

func (f *fakeInbox) OldestPending(ctx context.Context) (time.Time, bool, error) {
	if err := f.system(ctx); err != nil {
		return time.Time{}, false, err
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	var oldest time.Time
	for _, row := range f.rows {
		if !row.Processed && (oldest.IsZero() || row.ReceivedAt.Before(oldest)) {
			oldest = row.ReceivedAt
		}
	}
	return oldest, !oldest.IsZero(), nil
}

func (f *fakeInbox) row(id string) InboxRow {
	f.mu.Lock()
	defer f.mu.Unlock()
	return *f.rows[id]
}

type ingestEnv struct {
	syncEnv
	inbox    *fakeInbox
	ingestor *Ingestor
	now      time.Time
}

func newIngestEnv(t *testing.T, users ...domain.UserID) *ingestEnv {
	env := &ingestEnv{syncEnv: newSyncEnv(t, testPolicy(), users...), inbox: newFakeInbox(), now: t0.Add(time.Minute)}
	ingestor, err := NewIngestor(IngestDeps{
		Syncer: env.syncer, Units: env.units, System: env.units, State: env.state,
		Inbox: env.inbox, AcceptedEnvironments: []string{"SANDBOX", "PRODUCTION"},
		Now: func() time.Time { return env.now }, Jitter: func() float64 { return 1 }, Logger: newLogger(env.logs),
	})
	require.NoError(t, err)
	env.ingestor = ingestor
	return env
}

func event(id string, user domain.UserID) EventInput {
	return EventInput{
		ID: id, Type: "RENEWAL", Environment: "PRODUCTION", AppUserID: string(user),
		OriginalAppUserID: string(user), Aliases: []string{string(user)},
		EventTimestampMs: t0.UnixMilli(), ProductID: ptr("cc_pro_monthly"), Store: ptr("APP_STORE"),
		EntitlementIDs: []string{"pro"},
	}
}

func ptr[T any](v T) *T { return &v }

var digest = [32]byte{1, 2, 3}

func TestIngest_StoresTheAllowlistedProjectionThenPullsInline(t *testing.T) {
	env := newIngestEnv(t, userA)
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Minute), activeSub("sub-1", t0.Add(30*24*time.Hour)))
	in := event("evt-1", userA)
	in.CancelReason = ptr("UNSUBSCRIBE")

	result, err := env.ingestor.IngestEvent(t.Context(), in, digest)

	require.NoError(t, err)
	assert.Equal(t, IngestResult{Stored: true, Outcome: domain.OutcomeProcessed}, result)
	row := env.inbox.row("evt-1")
	assert.Equal(t, digest, row.BodySHA256)
	assert.Equal(t, "RENEWAL", row.Type)
	assert.True(t, row.EventAt.Equal(t0))
	assert.True(t, row.Processed)
	assert.Equal(t, domain.OutcomeProcessed, row.Outcome)
	assert.Equal(t, []domain.UserID{userA}, row.UserIDs)
	assert.True(t, row.NextAttemptAt.IsZero(), "a processed row leaves the backlog")
	var keys map[string]any
	require.NoError(t, json.Unmarshal(row.Projection, &keys))
	assert.ElementsMatch(t, []string{
		"id", "type", "environment", "app_user_id", "original_app_user_id", "aliases",
		"event_timestamp_ms", "product_id", "store", "entitlement_ids", "cancel_reason",
	}, slices.Collect(maps.Keys(keys)), "only allowlisted keys, never the raw body")
	assert.Equal(t, []domain.ReadPurpose{domain.PurposeWebhook}, env.source.purposes)
	assert.True(t, env.state.pros[userA].grant.EndsAt.After(t0))
	assert.Contains(t, env.logs.String(), `"event":"subscription_event_outcome","type":"RENEWAL","outcome":"processed"`,
		"the events-by-type-and-outcome metric (M7-4.5)")
	assert.NotContains(t, env.logs.String(), `"event":"subscription_transfer"`)
}

func TestIngest_DuplicateIsANoOp(t *testing.T) {
	env := newIngestEnv(t, userA)
	_, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)
	require.NoError(t, err)

	result, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)

	require.NoError(t, err)
	assert.Equal(t, IngestResult{Duplicate: true}, result)
	assert.Len(t, env.source.calls, 1, "only the inserting request processes the event")
}

func TestIngest_Validation(t *testing.T) {
	tests := map[string]func(*EventInput){
		"missing id":          func(e *EventInput) { e.ID = "" },
		"id over 128":         func(e *EventInput) { e.ID = strings.Repeat("e", 129) },
		"missing type":        func(e *EventInput) { e.Type = "" },
		"missing app user id": func(e *EventInput) { e.AppUserID = "" },
		"transfer without a destination": func(e *EventInput) {
			e.Type, e.AppUserID, e.TransferredFrom, e.TransferredTo = "TRANSFER", "", []string{"a"}, nil
		},
		"transfer to a blank id": func(e *EventInput) {
			e.Type, e.AppUserID, e.TransferredTo = "TRANSFER", "", []string{" "}
		},
		"missing timestamp":   func(e *EventInput) { e.EventTimestampMs = 0 },
		"unknown environment": func(e *EventInput) { e.Environment = "STAGING" },
		"missing environment": func(e *EventInput) { e.Environment = "" },
		"projection too large": func(e *EventInput) {
			e.Aliases = slices.Repeat([]string{strings.Repeat("a", 200)}, 100)
		},
	}
	for name, mutate := range tests {
		t.Run(name, func(t *testing.T) {
			env := newIngestEnv(t, userA)
			in := event("evt-1", userA)
			mutate(&in)
			_, err := env.ingestor.IngestEvent(t.Context(), in, digest)
			require.ErrorIs(t, err, ErrInvalidEvent)
			assert.Empty(t, env.inbox.rows, "nothing to store")
		})
	}
}

// Code review M7-3 minor: a row the database refuses by a CHECK can never be stored,
// so it is a 400 (RC stops retrying), not a 503.
func TestIngest_RowTheInboxRefusesIsInvalid(t *testing.T) {
	env := newIngestEnv(t, userA)
	env.inbox.insertErr = fmt.Errorf("%w: check violation", ErrInvalidEvent)

	_, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)

	require.ErrorIs(t, err, ErrInvalidEvent)
	assert.NotErrorIs(t, err, ErrInboxUnavailable)
}

func TestIngest_InboxDownIsUnavailable(t *testing.T) {
	env := newIngestEnv(t, userA)
	env.inbox.insertErr = errors.New("connection refused")

	_, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)

	require.ErrorIs(t, err, ErrInboxUnavailable)
	assert.Empty(t, env.source.calls)
}

// D6: RevenueCat down after the event is stored is still 200; our retry takes over.
func TestIngest_UpstreamFailureIsStoredForRetry(t *testing.T) {
	for name, readErr := range map[string]error{
		"outage":       errors.New("revenuecat upstream returned HTTP 503"),
		"budget spent": &domain.BudgetSpentError{RetryAfter: time.Second},
	} {
		t.Run(name, func(t *testing.T) {
			env := newIngestEnv(t, userA)
			env.source.errs[userA] = readErr

			result, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)

			require.NoError(t, err)
			assert.Equal(t, IngestResult{Stored: true, Outcome: domain.OutcomeFailedUpstream}, result)
			row := env.inbox.row("evt-1")
			assert.False(t, row.Processed)
			assert.Equal(t, 1, row.Attempts)
			assert.Equal(t, env.now.Add(time.Minute), row.NextAttemptAt)
			assert.Equal(t, domain.OutcomeFailedUpstream, row.Outcome)
		})
	}
}

func TestIngest_SkipsWithoutAPull(t *testing.T) {
	tests := []struct {
		name    string
		mutate  func(*EventInput)
		outcome domain.EventOutcome
	}{
		{"test event", func(e *EventInput) { e.Type = "TEST" }, domain.OutcomeSkippedTest},
		{"unaccepted environment", func(e *EventInput) { e.Environment = "SANDBOX" }, domain.OutcomeSkippedEnvironment},
		{"anonymous", func(e *EventInput) {
			e.AppUserID, e.OriginalAppUserID, e.Aliases = "$RCAnonymousID:abc", "", nil
		}, domain.OutcomeSkippedAnonymous},
		{"unknown user", func(e *EventInput) {
			e.AppUserID, e.OriginalAppUserID, e.Aliases = string(userC), "", nil
		}, domain.OutcomeSkippedUnknownUser},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			env := newIngestEnv(t, userA)
			env.ingestor.accepted = []string{"PRODUCTION"}
			in := event("evt-1", userA)
			tt.mutate(&in)

			result, err := env.ingestor.IngestEvent(t.Context(), in, digest)

			require.NoError(t, err)
			assert.Equal(t, tt.outcome, result.Outcome)
			assert.Empty(t, env.source.calls)
			assert.True(t, env.inbox.row("evt-1").Processed)
		})
	}
}

func TestIngest_SupersededWhenANewerReadIncludesTheEvent(t *testing.T) {
	env := newIngestEnv(t, userA)
	env.state.mirrors[userA] = Mirror{UserID: userA, State: domain.StateActive, StateAt: t0.Add(domain.SupersededMargin + time.Second)}

	result, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)

	require.NoError(t, err)
	assert.Equal(t, domain.OutcomeSuperseded, result.Outcome)
	assert.Empty(t, env.source.calls)
}

// A transfer is applied source-first: the source lets go before the destination's
// grant meets the unique pro index. RevenueCat sends TRANSFER without app_user_id; the
// inbox column then holds the first destination.
func TestIngest_TransferPullsSourceThenDestination(t *testing.T) {
	env := newIngestEnv(t, userA, userB)
	env.state.pros[userA] = proRow{grant: ProGrant{SubscriptionID: "sub-1", EndsAt: t0.Add(time.Hour)}}
	env.state.mirrors[userA] = Mirror{UserID: userA, State: domain.StateActive, StateAt: t0.Add(-time.Hour)}
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Minute))
	env.source.snapshots[userB] = snapshotOf(userB, t0.Add(time.Minute), activeSub("sub-1", t0.Add(30*24*time.Hour)))
	in := EventInput{
		ID: "evt-1", Type: "TRANSFER", Environment: "PRODUCTION", EventTimestampMs: t0.UnixMilli(),
		TransferredFrom: []string{string(userA)}, TransferredTo: []string{string(userB)},
	}

	result, err := env.ingestor.IngestEvent(t.Context(), in, digest)

	require.NoError(t, err)
	assert.Equal(t, domain.OutcomeProcessed, result.Outcome)
	assert.Equal(t, []domain.UserID{userA, userB}, env.source.calls, "source first")
	assert.Equal(t, 0, env.state.conflicts)
	assert.Equal(t, []string{"revoked/" + string(userA), "granted/" + string(userB)}, env.state.audits,
		"the source loses pro before the destination gains it")
	assert.Equal(t, string(userB), env.inbox.row("evt-1").AppUserID)
	assert.ElementsMatch(t, []domain.UserID{userA, userB}, env.inbox.row("evt-1").UserIDs)
	logs := env.logs.String()
	assert.Equal(t, 1, strings.Count(logs, `"event":"subscription_transfer"`), "one line: the destination gained pro")
	assert.Contains(t, logs, `"subscription_hash":"`+fakeHasher{}.Hash(domain.UserID("subscription:sub-1"))+`"`)
	assert.NotContains(t, logs, `"sub-1"`, "the store subscription id is hashed")
}

// An event naming two recipients revokes every matched user, grants none, and alerts.
func TestIngest_EventConflictRevokesAllGrantsNone(t *testing.T) {
	env := newIngestEnv(t, userA, userB)
	env.state.pros[userA] = proRow{grant: ProGrant{SubscriptionID: "sub-1", EndsAt: t0.Add(time.Hour)}}
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Minute), activeSub("sub-1", t0.Add(30*24*time.Hour)))
	env.source.snapshots[userB] = snapshotOf(userB, t0.Add(time.Minute), activeSub("sub-1", t0.Add(30*24*time.Hour)))
	in := event("evt-1", userA)
	in.Aliases = []string{string(userA), string(userB)}

	result, err := env.ingestor.IngestEvent(t.Context(), in, digest)

	require.NoError(t, err)
	assert.Equal(t, domain.OutcomeConflictMultiUser, result.Outcome)
	assert.Empty(t, env.state.pros)
	assert.Contains(t, env.logs.String(), `"path":"event"`)
	assert.NotContains(t, env.logs.String(), string(userB))
}

func TestBackoff(t *testing.T) {
	tests := []struct {
		attempts int
		jitter   float64
		want     time.Duration
	}{
		{1, 1, time.Minute},
		{2, 1, 2 * time.Minute},
		{7, 1, time.Hour},
		{30, 1, time.Hour},
		{3, 0, 2 * time.Minute},
		{3, 0.5, 3 * time.Minute},
	}
	for _, tt := range tests {
		assert.Equal(t, tt.want, backoff(tt.attempts, tt.jitter), "attempts %d jitter %v", tt.attempts, tt.jitter)
	}
}

func TestProcessDue_RetriesThenGivesUpAfter48Hours(t *testing.T) {
	env := newIngestEnv(t, userA)
	env.source.errs[userA] = errors.New("revenuecat upstream returned HTTP 503")
	_, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)
	require.NoError(t, err)

	env.now = env.now.Add(time.Minute)
	report, err := env.ingestor.ProcessDue(t.Context(), domain.PurposeReconcile, 10)
	require.NoError(t, err)
	assert.Equal(t, DueReport{Attempted: 1, Failed: 1}, report)
	assert.Equal(t, 2, env.inbox.row("evt-1").Attempts)
	assert.Equal(t, domain.PurposeReconcile, env.source.purposes[1])

	env.now = env.inbox.row("evt-1").ReceivedAt.Add(48 * time.Hour)
	report, err = env.ingestor.ProcessDue(t.Context(), domain.PurposeReconcile, 10)
	require.NoError(t, err)
	assert.Equal(t, DueReport{Attempted: 1, GaveUp: 1}, report)
	row := env.inbox.row("evt-1")
	assert.True(t, row.Processed, "out of the backlog")
	assert.Equal(t, domain.OutcomeFailedUpstream, row.Outcome)
	assert.Contains(t, env.logs.String(), `"event":"subscription_event_gave_up"`)
}

func TestProcessDue_RecoversWhenRevenueCatIsBack(t *testing.T) {
	env := newIngestEnv(t, userA)
	env.source.errs[userA] = errors.New("revenuecat upstream returned HTTP 503")
	_, err := env.ingestor.IngestEvent(t.Context(), event("evt-1", userA), digest)
	require.NoError(t, err)
	delete(env.source.errs, userA)
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(2*time.Minute), activeSub("sub-1", t0.Add(30*24*time.Hour)))

	env.now = env.now.Add(time.Minute)
	report, err := env.ingestor.ProcessDue(t.Context(), domain.PurposeReconcile, 10)

	require.NoError(t, err)
	assert.Equal(t, DueReport{Attempted: 1, Processed: 1}, report)
	assert.Equal(t, domain.OutcomeProcessed, env.inbox.row("evt-1").Outcome)
	assert.Contains(t, env.state.pros, userA)
}

func TestProcessDue_YieldsWhenTheBudgetIsSpent(t *testing.T) {
	env := newIngestEnv(t, userA, userB)
	env.source.errs[userA] = errors.New("revenuecat upstream returned HTTP 503")
	env.source.errs[userB] = errors.New("revenuecat upstream returned HTTP 503")
	for _, id := range []string{"evt-1", "evt-2"} {
		_, err := env.ingestor.IngestEvent(t.Context(), event(id, map[string]domain.UserID{"evt-1": userA, "evt-2": userB}[id]), digest)
		require.NoError(t, err)
	}
	env.source.errs[userA] = &domain.BudgetSpentError{RetryAfter: time.Second}
	env.now = env.now.Add(time.Minute)

	report, err := env.ingestor.ProcessDue(t.Context(), domain.PurposeReconcile, 10)

	require.ErrorIs(t, err, domain.ErrReadBudgetSpent)
	assert.Equal(t, DueReport{Attempted: 1}, report, "stops at the first spent read")
	assert.Equal(t, 1, env.inbox.row("evt-1").Attempts, "a spent share is not an attempt")
	assert.Equal(t, 1, env.inbox.row("evt-2").Attempts)
}

func TestNewIngestor_RequiresItsPorts(t *testing.T) {
	_, err := NewIngestor(IngestDeps{})
	require.Error(t, err)
}

// The inline budget: processing gets its own deadline and survives the request's
// cancellation (the event is already durable).
func TestIngest_ProcessingOutlivesTheRequestContext(t *testing.T) {
	env := newIngestEnv(t, userA)
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Minute), activeSub("sub-1", t0.Add(30*24*time.Hour)))
	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	result, err := env.ingestor.IngestEvent(ctx, event("evt-1", userA), digest)

	require.NoError(t, err)
	assert.Equal(t, domain.OutcomeProcessed, result.Outcome)
}

// TestMetricType: the outcome metric's type label is a closed set, so a crafted
// webhook type cannot inflate the label's cardinality (security review M7-4 I5).
func TestMetricType(t *testing.T) {
	for in, want := range map[string]string{
		"RENEWAL": "RENEWAL", "TRANSFER": "TRANSFER", "TEST": "TEST", "INITIAL_PURCHASE": "INITIAL_PURCHASE",
		"renewal": "other", "MADE_UP_TYPE_1": "other", "": "other",
	} {
		assert.Equal(t, want, metricType(in), in)
	}
}

func TestIngest_UnknownTypeIsLoggedAsOther(t *testing.T) {
	env := newIngestEnv(t, userA)
	env.source.snapshots[userA] = snapshotOf(userA, t0.Add(time.Minute), activeSub("sub-1", t0.Add(30*24*time.Hour)))
	in := event("evt-odd", userA)
	in.Type = "SOMETHING_NEW_42"

	_, err := env.ingestor.IngestEvent(t.Context(), in, digest)

	require.NoError(t, err)
	assert.Contains(t, env.logs.String(), `"event":"subscription_event_outcome","type":"other"`)
	assert.NotContains(t, env.logs.String(), "SOMETHING_NEW_42")
}

func TestProcessDue_PagesUntilTheBacklogIsDrained(t *testing.T) {
	env := newIngestEnv(t, userA, userB, userC)
	for n, user := range []domain.UserID{userA, userB, userC, userA, userB} {
		env.source.errs[user] = errors.New("revenuecat upstream returned HTTP 503")
		_, err := env.ingestor.IngestEvent(t.Context(), event(fmt.Sprintf("evt-%d", n), user), digest)
		require.NoError(t, err)
		delete(env.source.errs, user)
	}
	env.now = env.now.Add(time.Minute)
	before := len(env.source.calls)

	report, err := env.ingestor.ProcessDue(t.Context(), domain.PurposeReconcile, 2)

	require.NoError(t, err)
	assert.Equal(t, DueReport{Attempted: 5, Processed: 5}, report, "every page, not only the first")
	assert.Len(t, env.source.calls[before:], 3, "one pull per user across pages")
}
