//go:build integration

package store_test

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"fmt"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

func TestStoreConsentAndIdempotencyUseCallerTransactionAnd24HourWindow(t *testing.T) {
	e := newEnv(t)
	keyHash := sha256.Sum256([]byte("synthetic-idempotency-key"))
	now := time.Date(2026, 12, 12, 10, 0, 0, 0, time.UTC)

	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		return e.store.Accept(ctx, userA, domain.ConsentVersion("2026-12-v2"))
	}))
	var accepted bool
	require.NoError(t, e.txm.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		var err error
		accepted, err = e.store.HasAccepted(ctx, userA, domain.ConsentVersion("2026-12-v2"))
		return err
	}))
	require.True(t, accepted)
	require.NoError(t, e.txm.ReadOnly(t.Context(), userB, func(ctx context.Context) error {
		var err error
		accepted, err = e.store.HasAccepted(ctx, userB, domain.ConsentVersion("2026-12-v2"))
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

func TestStoreWithdrawConsentPreservesHistoryAndAllowsReacceptance(t *testing.T) {
	e := newEnv(t)
	now := time.Date(2026, 12, 18, 10, 0, 0, 0, time.UTC)
	version := domain.ConsentVersion("2026-12-v2")

	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		return e.store.Accept(ctx, userA, version)
	}))
	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		return e.store.Withdraw(ctx, userA, now)
	}))

	var accepted bool
	require.NoError(t, e.txm.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		var err error
		accepted, err = e.store.HasAccepted(ctx, userA, version)
		return err
	}))
	require.False(t, accepted)

	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		return e.store.Accept(ctx, userA, version)
	}))
	require.NoError(t, e.txm.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		var err error
		accepted, err = e.store.HasAccepted(ctx, userA, version)
		return err
	}))
	require.True(t, accepted)

	var rows int
	require.NoError(t, pgtest.AsUser(t.Context(), e.app, userA, func(tx *sql.Tx) error {
		return tx.QueryRowContext(t.Context(), `SELECT count(*) FROM ai_consents WHERE user_id = $1 AND version = $2`, userA, version).Scan(&rows)
	}))
	require.Equal(t, 2, rows, "withdrawal and reacceptance preserve both audit records")
}

func TestStoreClaimConcurrentSameKeyHasOneWinner(t *testing.T) {
	e := newEnv(t)
	now := time.Date(2026, 12, 12, 10, 0, 0, 0, time.UTC)
	keyHash := sha256.Sum256([]byte("concurrent-claim-key"))
	assertConcurrentClaimWinner(t, e, keyHash, now)
}

func TestStoreClaimConcurrentExpiredKeyHasOneWinner(t *testing.T) {
	e := newEnv(t)
	now := time.Date(2026, 12, 12, 10, 0, 0, 0, time.UTC)
	keyHash := sha256.Sum256([]byte("concurrent-expired-claim-key"))
	// FORCE RLS applies to the owner too, so seed the expired row as the user.
	require.NoError(t, pgtest.AsUser(t.Context(), e.app, userA, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(t.Context(), `
			INSERT INTO ai_idempotency_keys (user_id, kind, key_hash, created_at)
			VALUES ($1::uuid, 'extract', $2, $3)`, userA, keyHash[:], now.Add(-24*time.Hour-time.Second))
		return err
	}))

	assertConcurrentClaimWinner(t, e, keyHash, now)
}

func TestStoreReleaseOnlyDeletesCallersIdempotencyKey(t *testing.T) {
	e := newEnv(t)
	now := time.Date(2026, 12, 12, 10, 0, 0, 0, time.UTC)
	keyHash := sha256.Sum256([]byte("release-isolation-key"))
	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		claimed, err := e.store.Claim(ctx, userA, "extract", keyHash, now)
		require.True(t, claimed)
		return err
	}))
	require.NoError(t, e.txm.ReadWrite(t.Context(), userB, func(ctx context.Context) error {
		return e.store.Release(ctx, userA, "extract", keyHash)
	}))
	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		claimed, err := e.store.Claim(ctx, userA, "extract", keyHash, now.Add(time.Minute))
		require.False(t, claimed, "user B's RLS-scoped release must leave A's row intact")
		return err
	}))
	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		return e.store.Release(ctx, userA, "extract", keyHash)
	}))
	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		claimed, err := e.store.Claim(ctx, userA, "extract", keyHash, now.Add(2*time.Minute))
		require.True(t, claimed, "user A can release their own row")
		return err
	}))
}

func assertConcurrentClaimWinner(t *testing.T, e *env, keyHash [32]byte, now time.Time) {
	t.Helper()
	const workers = 8
	start := make(chan struct{})
	claimed := make(chan bool, workers)
	errs := make(chan error, workers)
	var wg sync.WaitGroup
	for i := range workers {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			var won bool
			err := e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
				var err error
				won, err = e.store.Claim(ctx, userA, "extract", keyHash, now.Add(time.Duration(i)))
				return err
			})
			if err != nil {
				errs <- fmt.Errorf("claimer %d: %w", i, err)
				return
			}
			claimed <- won
		}(i)
	}
	close(start)
	wg.Wait()
	close(errs)
	close(claimed)
	for err := range errs {
		require.NoError(t, err)
	}
	wins := 0
	for won := range claimed {
		if won {
			wins++
		}
	}
	require.Equal(t, 1, wins, "only one concurrent transaction may claim a key")
}
