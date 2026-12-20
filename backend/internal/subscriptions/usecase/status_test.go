package usecase

import (
	"context"
	"crypto/sha256"
	"errors"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

type fakeMirrors struct {
	mu    sync.Mutex
	rows  map[domain.UserID]Mirror
	err   error
	reads []domain.UserID
}

func (f *fakeMirrors) Mirror(ctx context.Context, user domain.UserID) (Mirror, bool, error) {
	if _, ok := inUnit(ctx); !ok {
		return Mirror{}, false, errors.New("mirror read outside a unit of work")
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	f.reads = append(f.reads, user)
	m, ok := f.rows[user]
	return m, ok, f.err
}

type fakeAccess struct {
	view access.View
	err  error
}

func (f fakeAccess) View(ctx context.Context, _ string) (access.View, error) {
	if _, ok := inUnit(ctx); !ok {
		return access.View{}, errors.New("access read outside the status unit of work")
	}
	return f.view, f.err
}

func newStatusReader(t *testing.T, mirrors *fakeMirrors, view fakeAccess) *StatusReader {
	t.Helper()
	r, err := NewStatusReader(&fakeUnits{store: newFakeState()}, mirrors, view)
	require.NoError(t, err)
	return r
}

func TestStatusReader_Get(t *testing.T) {
	expires := t0.Add(30 * 24 * time.Hour)
	stateAt := t0.Add(-time.Minute)
	tests := []struct {
		name     string
		mirror   *Mirror
		wantPlan *StatusPlan
		wantAt   *time.Time
	}{
		{name: "no row: no plan and never synced"},
		{
			name:   "a none row: no plan, synced at the read",
			mirror: &Mirror{UserID: userA, State: domain.StateNone, StateAt: stateAt},
			wantAt: &stateAt,
		},
		{
			name: "an active production plan",
			mirror: &Mirror{
				UserID: userA, State: domain.StateActive, ProductID: ptr("cc_pro_monthly"), Period: ptr("monthly"),
				Store: ptr("app_store"), Environment: ptr("production"), ExpiresAt: &expires, WillRenew: true,
				ManagementURL: ptr("https://apps.apple.com/account/subscriptions"), StateAt: stateAt,
			},
			wantPlan: &StatusPlan{
				ProductID: "cc_pro_monthly", Period: ptr("monthly"), Store: "app_store", State: domain.StateActive,
				ExpiresAt: expires, WillRenew: true, ManagementURL: ptr("https://apps.apple.com/account/subscriptions"),
			},
			wantAt: &stateAt,
		},
		{
			name: "an expired sandbox plan with an unknown product keeps a null period",
			mirror: &Mirror{
				UserID: userA, State: domain.StateExpired, ProductID: ptr("legacy"), Store: ptr("play_store"),
				Environment: ptr("sandbox"), ExpiresAt: &expires, StateAt: stateAt,
			},
			wantPlan: &StatusPlan{ProductID: "legacy", Store: "play_store", State: domain.StateExpired, ExpiresAt: expires, Sandbox: true},
			wantAt:   &stateAt,
		},
		{
			name:   "a row missing its store is shown without a plan, never a half plan",
			mirror: &Mirror{UserID: userA, State: domain.StateActive, ProductID: ptr("cc_pro_monthly"), ExpiresAt: &expires, StateAt: stateAt},
			wantAt: &stateAt,
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			mirrors := &fakeMirrors{rows: map[domain.UserID]Mirror{}}
			if tt.mirror != nil {
				mirrors.rows[userA] = *tt.mirror
			}
			view := access.View{Level: access.LevelPro}

			got, err := newStatusReader(t, mirrors, fakeAccess{view: view}).Get(t.Context(), userA)

			require.NoError(t, err)
			assert.Equal(t, view, got.Access)
			assert.Equal(t, tt.wantPlan, got.Plan)
			assert.Equal(t, tt.wantAt, got.SyncedAt)
		})
	}

	t.Run("a failed read is an error", func(t *testing.T) {
		_, err := newStatusReader(t, &fakeMirrors{err: errBoom}, fakeAccess{}).Get(t.Context(), userA)
		require.ErrorIs(t, err, errBoom)
		_, err = newStatusReader(t, &fakeMirrors{}, fakeAccess{err: errBoom}).Get(t.Context(), userA)
		require.ErrorIs(t, err, errBoom)
	})
}

var errBoom = errors.New("boom")

type fakeUserSyncer struct {
	mu    sync.Mutex
	calls []domain.UserID
	err   error
	purp  []domain.ReadPurpose
	// entered, when set, receives once per read; the read then waits for release.
	entered chan struct{}
	release chan struct{}
	// hang makes a read wait for its context to end.
	hang bool
}

// syncReadAt is the fake read's sent instant.
var syncReadAt = t0.Add(-time.Second)

func (f *fakeUserSyncer) SyncUser(ctx context.Context, user domain.UserID, purpose domain.ReadPurpose) (SyncResult, error) {
	if _, nested := inUnit(ctx); nested {
		return SyncResult{}, errors.New("the RevenueCat read ran inside a unit of work")
	}
	f.mu.Lock()
	f.calls = append(f.calls, user)
	f.purp = append(f.purp, purpose)
	f.mu.Unlock()
	if f.entered != nil {
		f.entered <- struct{}{}
		<-f.release
	}
	if f.hang {
		<-ctx.Done()
		return SyncResult{}, ctx.Err()
	}
	return SyncResult{ReadAt: syncReadAt}, f.err
}

type storedKey struct {
	hash    [32]byte
	at      time.Time
	stateAt time.Time // the none row's rc_state_at when the key creates the row
}

type fakeSyncKeys struct {
	mu        sync.Mutex
	keys      map[domain.UserID]storedKey
	recordErr error
}

func (f *fakeSyncKeys) LastSyncKey(ctx context.Context, user domain.UserID) ([32]byte, time.Time, bool, error) {
	if u, ok := inUnit(ctx); !ok || u.user != string(user) {
		return [32]byte{}, time.Time{}, false, errors.New("key read outside the user's unit of work")
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	k, ok := f.keys[user]
	return k.hash, k.at, ok, nil
}

func (f *fakeSyncKeys) RecordSyncKey(ctx context.Context, user domain.UserID, hash [32]byte, at, stateAt time.Time) error {
	if u, ok := inUnit(ctx); !ok || u.user != string(user) {
		return errors.New("key write outside the user's unit of work")
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.recordErr != nil {
		return f.recordErr
	}
	f.keys[user] = storedKey{hash: hash, at: at, stateAt: stateAt}
	return nil
}

type syncStatusEnv struct {
	uc      *SubscriptionSync
	syncer  *fakeUserSyncer
	keys    *fakeSyncKeys
	mirrors *fakeMirrors
	logs    *syncBuffer
}

func newSyncStatusEnv(t *testing.T, now time.Time) syncStatusEnv {
	t.Helper()
	e := syncStatusEnv{
		syncer: &fakeUserSyncer{}, keys: &fakeSyncKeys{keys: map[domain.UserID]storedKey{}},
		mirrors: &fakeMirrors{rows: map[domain.UserID]Mirror{}}, logs: &syncBuffer{},
	}
	reader := newStatusReader(t, e.mirrors, fakeAccess{view: access.View{Level: access.LevelTrial}})
	uc, err := NewSubscriptionSync(SubscriptionSyncDeps{
		Syncer: e.syncer, Units: &fakeUnits{store: newFakeState()}, Keys: e.keys, Status: reader,
		Hasher: fakeHasher{}, Now: func() time.Time { return now }, Logger: newLogger(e.logs),
	})
	require.NoError(t, err)
	e.uc = uc
	return e
}

func TestSubscriptionSync(t *testing.T) {
	keyHash := sha256.Sum256([]byte("key-1"))

	t.Run("a new key pulls RevenueCat for the caller only, records the key and answers the status", func(t *testing.T) {
		e := newSyncStatusEnv(t, t0)

		got, err := e.uc.Sync(t.Context(), userA, "key-1")

		require.NoError(t, err)
		assert.Equal(t, []domain.UserID{userA}, e.syncer.calls)
		assert.Equal(t, []domain.ReadPurpose{domain.PurposeSync}, e.syncer.purp, "the sync share of the budget")
		assert.Equal(t, storedKey{hash: keyHash, at: t0, stateAt: syncReadAt}, e.keys.keys[userA],
			"only the key's SHA-256 is stored, with the read instant for a user without a mirror row")
		assert.Equal(t, access.LevelTrial, got.Access.Level)
		assert.Contains(t, e.logs.String(), `"event":"subscription_sync"`)
		assert.Contains(t, e.logs.String(), `"replay":false`)
		assert.NotContains(t, e.logs.String(), string(userA))
		assert.NotContains(t, e.logs.String(), "key-1")
	})

	t.Run("the same key within 24 hours replays the stored status without a read", func(t *testing.T) {
		e := newSyncStatusEnv(t, t0)
		e.keys.keys[userA] = storedKey{hash: keyHash, at: t0.Add(-23 * time.Hour)}

		_, err := e.uc.Sync(t.Context(), userA, "key-1")

		require.NoError(t, err)
		assert.Empty(t, e.syncer.calls)
		assert.Equal(t, []domain.UserID{userA}, e.mirrors.reads)
		assert.Contains(t, e.logs.String(), `"replay":true`)
	})

	t.Run("the same key after 24 hours, or another key, reads again", func(t *testing.T) {
		for name, stored := range map[string]storedKey{
			"stale":   {hash: keyHash, at: t0.Add(-24 * time.Hour)},
			"another": {hash: sha256.Sum256([]byte("key-0")), at: t0.Add(-time.Minute)},
		} {
			e := newSyncStatusEnv(t, t0)
			e.keys.keys[userA] = stored

			_, err := e.uc.Sync(t.Context(), userA, "key-1")

			require.NoError(t, err, name)
			assert.Equal(t, []domain.UserID{userA}, e.syncer.calls, name)
		}
	})

	t.Run("another user's key never replays for the caller", func(t *testing.T) {
		e := newSyncStatusEnv(t, t0)
		e.keys.keys[userB] = storedKey{hash: keyHash, at: t0}

		_, err := e.uc.Sync(t.Context(), userA, "key-1")

		require.NoError(t, err)
		assert.Equal(t, []domain.UserID{userA}, e.syncer.calls)
	})

	t.Run("RevenueCat unavailable is ErrSyncUnavailable and records no key", func(t *testing.T) {
		for _, cause := range []error{ErrUpstream, context.DeadlineExceeded} {
			e := newSyncStatusEnv(t, t0)
			e.syncer.err = cause

			_, err := e.uc.Sync(t.Context(), userA, "key-1")

			require.ErrorIs(t, err, ErrSyncUnavailable, cause.Error())
			assert.Empty(t, e.keys.keys)
		}
	})

	t.Run("a spent sync share keeps the budget error and its wait", func(t *testing.T) {
		e := newSyncStatusEnv(t, t0)
		e.syncer.err = &domain.BudgetSpentError{RetryAfter: 3 * time.Second}

		_, err := e.uc.Sync(t.Context(), userA, "key-1")

		var spent *domain.BudgetSpentError
		require.ErrorAs(t, err, &spent)
		assert.Equal(t, 3*time.Second, spent.RetryAfter)
		assert.Empty(t, e.keys.keys)
	})

	t.Run("a holder conflict answers the stored status and leaves the key unrecorded", func(t *testing.T) {
		e := newSyncStatusEnv(t, t0)
		e.syncer.err = ErrHolderConflict

		got, err := e.uc.Sync(t.Context(), userA, "key-1")

		require.NoError(t, err)
		assert.Equal(t, access.LevelTrial, got.Access.Level)
		assert.Empty(t, e.keys.keys, "a retry with the same key pulls again")
		assert.Contains(t, e.logs.String(), `"outcome":"holder_conflict"`)
	})

	t.Run("any other failure is an error", func(t *testing.T) {
		e := newSyncStatusEnv(t, t0)
		e.syncer.err = errBoom
		_, err := e.uc.Sync(t.Context(), userA, "key-1")
		require.ErrorIs(t, err, errBoom)

		e = newSyncStatusEnv(t, t0)
		e.keys.recordErr = errBoom
		_, err = e.uc.Sync(t.Context(), userA, "key-1")
		require.ErrorIs(t, err, errBoom)
	})

	t.Run("concurrent requests with one key share one pull; another key or user pulls on its own", func(t *testing.T) {
		e := newSyncStatusEnv(t, t0)
		e.syncer.entered = make(chan struct{}, 4)
		e.syncer.release = make(chan struct{})
		results := make(chan error, 4)
		start := func(user domain.UserID, key string) {
			go func() { _, err := e.uc.Sync(t.Context(), user, key); results <- err }()
		}

		start(userA, "key-1")
		<-e.syncer.entered // the first pull is in flight
		start(userA, "key-1")
		start(userA, "key-2")
		start(userB, "key-1")
		<-e.syncer.entered
		<-e.syncer.entered
		time.Sleep(50 * time.Millisecond) // the duplicate reaches the in-flight pull
		close(e.syncer.release)
		for range 4 {
			require.NoError(t, <-results)
		}

		e.syncer.mu.Lock()
		defer e.syncer.mu.Unlock()
		assert.ElementsMatch(t, []domain.UserID{userA, userA, userB}, e.syncer.calls,
			"(userA, key-1) once, (userA, key-2) once, (userB, key-1) once")
	})
}

// TestSubscriptionSync_SharedPullHasADeadline: the shared read outlives its callers'
// cancellation but not sharedPullTimeout; a read past it is unavailable and frees
// the flight, so the next request reads again.
func TestSubscriptionSync_SharedPullHasADeadline(t *testing.T) {
	assert.Equal(t, 30*time.Second, sharedPullTimeout)
	e := newSyncStatusEnv(t, t0)
	e.uc.pullTimeout = 20 * time.Millisecond
	e.syncer.hang = true

	_, err := e.uc.Sync(t.Context(), userA, "key-1")
	require.ErrorIs(t, err, ErrSyncUnavailable)
	assert.Empty(t, e.keys.keys)

	e.syncer.mu.Lock()
	e.syncer.hang = false
	e.syncer.mu.Unlock()
	_, err = e.uc.Sync(t.Context(), userA, "key-1")
	require.NoError(t, err, "the flight was released")
	assert.Len(t, e.syncer.calls, 2)
}

func TestNewSubscriptionSync_needsItsPorts(t *testing.T) {
	_, err := NewSubscriptionSync(SubscriptionSyncDeps{})
	require.Error(t, err)
	_, err = NewStatusReader(nil, nil, nil)
	require.Error(t, err)
}
