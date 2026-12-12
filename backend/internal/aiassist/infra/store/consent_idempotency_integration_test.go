//go:build integration

package store_test

import (
	"context"
	"crypto/sha256"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

func TestStoreConsentAndIdempotencyUseCallerTransactionAnd24HourWindow(t *testing.T) {
	e := newEnv(t)
	keyHash := sha256.Sum256([]byte("synthetic-idempotency-key"))
	now := time.Date(2026, 12, 12, 10, 0, 0, 0, time.UTC)

	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		return e.store.Accept(ctx, userA, domain.ConsentVersion("2026-12-v1"))
	}))
	var accepted bool
	require.NoError(t, e.txm.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		var err error
		accepted, err = e.store.HasAccepted(ctx, userA, domain.ConsentVersion("2026-12-v1"))
		return err
	}))
	require.True(t, accepted)
	require.NoError(t, e.txm.ReadOnly(t.Context(), userB, func(ctx context.Context) error {
		var err error
		accepted, err = e.store.HasAccepted(ctx, userB, domain.ConsentVersion("2026-12-v1"))
		return err
	}))
	require.False(t, accepted, "RLS hides A's consent from B")

	claim := func(at time.Time) bool {
		t.Helper()
		var claimed bool
		require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
			var err error
			claimed, err = e.store.Claim(ctx, userA, "extract", keyHash, at)
			return err
		}))
		return claimed
	}
	require.True(t, claim(now))
	require.False(t, claim(now.Add(23*time.Hour)))
	require.True(t, claim(now.Add(24*time.Hour)))
}
