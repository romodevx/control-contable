//go:build integration

package store_test

import (
	"context"
	"database/sql"
	"os"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/store"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

func TestMain(m *testing.M) { os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up))) }

const (
	userA = "0199d4a2-0000-7000-8000-0000000009aa"
	userB = "0199d4a2-0000-7000-8000-0000000009bb"
)

const insertUserSQL = `
WITH v(id, digest) AS (SELECT $1::uuid, sha256(convert_to($1::text, 'UTF8')))
INSERT INTO users (id, email_hash, email_encrypted, email_key_id, password_hash, name)
SELECT id, digest, '\x0001'::bytea || digest || digest, 1,
       '$argon2id$v=19$m=8,t=1,p=1$' || rtrim(encode(digest, 'base64'), '=') || '$' || rtrim(encode(digest, 'base64'), '='),
       'Fixture'
FROM v`

type env struct {
	app   *sql.DB
	owner *sql.DB
	txm   *pgdb.TxManager
	store store.Store
}

func newEnv(t *testing.T) *env {
	t.Helper()
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	txm, err := pgdb.NewTxManager(app)
	require.NoError(t, err)
	e := &env{app: app, owner: db.Connect(t, pgtest.RoleOwner), txm: txm, store: store.New()}
	for _, userID := range []string{userA, userB} {
		require.NoError(t, pgtest.AsUser(t.Context(), app, userID, func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), insertUserSQL, userID)
			return err
		}))
	}
	return e
}

func (e *env) insert(t *testing.T, userID string, kind domain.Kind, outcome domain.Outcome) {
	t.Helper()
	require.NoError(t, e.txm.ReadWrite(t.Context(), userID, func(ctx context.Context) error {
		return e.store.Insert(ctx, usecase.UsageRecord{UserID: userID, Kind: kind, Usage: domain.Usage{Model: "fixture"}, Outcome: outcome})
	}))
}

func TestStoreCountsOnlySuccessfulRowsForTheRLSUserAndWindow(t *testing.T) {
	e := newEnv(t)
	e.insert(t, userA, domain.KindScan, domain.OutcomeOK)
	e.insert(t, userA, domain.KindScan, domain.OutcomeNotReadable)
	e.insert(t, userB, domain.KindScan, domain.OutcomeOK)

	var count int
	require.NoError(t, e.txm.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		var err error
		count, err = e.store.CountOK(ctx, userA, domain.KindScan, nil)
		return err
	}))
	assert.Equal(t, 1, count, "A cannot count B's rows and failed outcomes are excluded")

	future := time.Now().Add(time.Hour)
	require.NoError(t, e.txm.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		var err error
		count, err = e.store.CountOK(ctx, userA, domain.KindScan, &future)
		return err
	}))
	assert.Zero(t, count, "the created_at window is applied")
}

func TestStoreRecordsEconomicActivityLedgerKind(t *testing.T) {
	e := newEnv(t)
	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		return e.store.Insert(ctx, usecase.UsageRecord{
			UserID: userA, Kind: domain.KindActivity, PromptVersion: "activity-suggestion-v1",
			Usage:        domain.Usage{Model: "claude-haiku-5-5", InputTokens: 17, OutputTokens: 8},
			CostMicroUSD: 42, Outcome: domain.OutcomeOK, RequestID: "activity-test-request",
		})
	}))
	var kind, model, promptVersion, requestID string
	var inputTokens, outputTokens int64
	var cost int64
	// ai_usage has FORCE RLS: read it back as its user, not as the owner.
	require.NoError(t, pgtest.AsUser(t.Context(), e.app, userA, func(tx *sql.Tx) error {
		return tx.QueryRowContext(t.Context(), `SELECT kind, model, prompt_version, input_tokens, output_tokens, cost_micro_usd, request_id FROM ai_usage WHERE user_id=$1`, userA).
			Scan(&kind, &model, &promptVersion, &inputTokens, &outputTokens, &cost, &requestID)
	}))
	assert.Equal(t, "activity", kind)
	assert.Equal(t, "claude-haiku-5-5", model)
	assert.Equal(t, "activity-suggestion-v1", promptVersion)
	assert.EqualValues(t, 17, inputTokens)
	assert.EqualValues(t, 8, outputTokens)
	assert.EqualValues(t, 42, cost)
	assert.Equal(t, "activity-test-request", requestID)
}

func TestStoreWritesAndReadsCorpusVersion(t *testing.T) {
	e := newEnv(t)
	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		return e.store.Insert(ctx, usecase.UsageRecord{
			UserID: userA, Kind: domain.KindAdvice, PromptVersion: "legal-grounded-advice-v1",
			CorpusVersion: "2027.1", Usage: domain.Usage{Model: "claude-haiku-5-5", InputTokens: 21, OutputTokens: 9},
			CostMicroUSD: 12, Outcome: domain.OutcomeOK, RequestID: "grounded-corpus-version",
		})
	}))
	var corpusVersion string
	require.NoError(t, pgtest.AsUser(t.Context(), e.app, userA, func(tx *sql.Tx) error {
		return tx.QueryRowContext(t.Context(), `SELECT corpus_version FROM ai_usage WHERE user_id=$1 AND request_id=$2`, userA, "grounded-corpus-version").Scan(&corpusVersion)
	}))
	assert.Equal(t, "2027.1", corpusVersion)
}

func TestStoreLockedCountAndInsertSerializesConcurrentQuotaSpends(t *testing.T) {
	e := newEnv(t)
	const cap = 3
	const requests = 24
	var wg sync.WaitGroup
	errCh := make(chan error, requests)
	for range requests {
		wg.Add(1)
		go func() {
			defer wg.Done()
			err := e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
				if err := e.store.LockUser(ctx, userA); err != nil {
					return err
				}
				used, err := e.store.CountOK(ctx, userA, domain.KindScan, nil)
				if err != nil || used >= cap {
					return err
				}
				return e.store.Insert(ctx, usecase.UsageRecord{UserID: userA, Kind: domain.KindScan, Usage: domain.Usage{Model: "fixture"}, Outcome: domain.OutcomeOK})
			})
			if err != nil {
				errCh <- err
			}
		}()
	}
	wg.Wait()
	close(errCh)
	for err := range errCh {
		require.NoError(t, err)
	}
	var count int
	require.NoError(t, e.txm.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		var err error
		count, err = e.store.CountOK(ctx, userA, domain.KindScan, nil)
		return err
	}))
	assert.Equal(t, cap, count)
}

func TestStoreCountBilledSinceExcludesZeroTokenCalls(t *testing.T) {
	e := newEnv(t)
	require.NoError(t, e.txm.ReadWrite(t.Context(), userA, func(ctx context.Context) error {
		if err := e.store.Insert(ctx, usecase.UsageRecord{UserID: userA, Kind: domain.KindScan, Usage: domain.Usage{Model: "fixture", InputTokens: 12}, Outcome: domain.OutcomeError}); err != nil {
			return err
		}
		return e.store.Insert(ctx, usecase.UsageRecord{UserID: userA, Kind: domain.KindScan, Usage: domain.Usage{Model: "fixture"}, Outcome: domain.OutcomeError})
	}))

	var count int
	require.NoError(t, e.txm.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		var err error
		count, err = e.store.CountBilledSince(ctx, userA, time.Now().Add(-time.Hour))
		return err
	}))
	assert.Equal(t, 1, count)
}
