//go:build integration

package store_test

import (
	"context"
	"crypto/sha256"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
)

// TestSyncKeys_RecordWithoutAMirrorRow: a key recorded for a user with no mirror row
// creates a none row at the read's instant, so the same key replays (code review
// M7-4 m1); a later RevenueCat state supersedes it.
func TestSyncKeys_RecordWithoutAMirrorRow(t *testing.T) {
	e := newEnv(t)
	keys := store.NewSyncKeys()
	hash := sha256.Sum256([]byte("key-1"))
	readAt := t0.Add(-time.Minute)

	require.NoError(t, e.units.ReadWrite(t.Context(), string(userA), func(ctx context.Context) error {
		if err := keys.Lock(ctx, userA); err != nil {
			return err
		}
		return keys.RecordSyncKey(ctx, userA, hash, t0, readAt)
	}))

	require.NoError(t, e.units.ReadOnly(t.Context(), string(userA), func(ctx context.Context) error {
		got, at, found, err := keys.LastSyncKey(ctx, userA)
		require.True(t, found)
		assert.Equal(t, hash, got)
		assert.WithinDuration(t, t0, at, time.Millisecond)
		return err
	}))
	row := e.read(t, userA)
	assert.Equal(t, "none", row.state)
	assert.WithinDuration(t, readAt, row.stateAt, time.Millisecond)

	_, err := e.syncer(t, source{read: func(context.Context, domain.UserID) (domain.Snapshot, error) {
		return snapshot(userA, t0, active("sub-1", t0.Add(30*24*time.Hour))), nil
	}}).SyncUser(t.Context(), userA, domain.PurposeSync)
	require.NoError(t, err)
	assert.Equal(t, "active", e.read(t, userA).state, "the placeholder never blocks a real read")
}
