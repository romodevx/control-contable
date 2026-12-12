package usecase_test

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

func TestQuotaServiceRunMetersOnlySuccessAndRejectsAtLimit(t *testing.T) {
	ledger := &memoryLedger{}
	loc, _ := time.LoadLocation("America/Mexico_City")
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, domain.QuotaPolicy{Location: loc,
		TrialScanLimit: 1, TrialAdviceLimit: 1, PaidScanLimit: 2, PaidAdviceLimit: 2,
	}, clock.NewFixed(time.Date(2026, 12, 11, 10, 0, 0, 0, clock.Location())), slog.New(slog.DiscardHandler))
	require.NoError(t, err)

	usage := domain.Usage{Model: "test-model", InputTokens: 4, OutputTokens: 2}
	got, err := service.Run(context.Background(), userID, domain.KindScan, "req-ok", func(context.Context) (domain.Usage, domain.Outcome, int64, error) {
		return usage, domain.OutcomeOK, 5, nil
	})
	require.NoError(t, err)
	require.Equal(t, usage, got)

	called := false
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req-denied", func(context.Context) (domain.Usage, domain.Outcome, int64, error) {
		called = true
		return usage, domain.OutcomeOK, 5, nil
	})
	require.ErrorIs(t, err, usecase.ErrQuotaExhausted)
	require.False(t, called, "quota refusal must happen before provider access")
	require.Len(t, ledger.rows, 1)
}

func TestQuotaServiceRunRecordsFailureWithoutConsumingQuota(t *testing.T) {
	ledger := &memoryLedger{}
	loc, _ := time.LoadLocation("America/Mexico_City")
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, domain.QuotaPolicy{Location: loc, TrialScanLimit: 1}, clock.NewSystem(), slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	providerErr := errors.New("provider unavailable")
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req-fail", func(context.Context) (domain.Usage, domain.Outcome, int64, error) {
		return domain.Usage{Model: "model"}, domain.OutcomeError, 0, providerErr
	})
	require.ErrorIs(t, err, providerErr)
	require.Len(t, ledger.rows, 1)
	require.Equal(t, domain.OutcomeError, ledger.rows[0].Outcome)

	quota, err := service.State(context.Background(), userID)
	require.NoError(t, err)
	require.Zero(t, quota.Scans.Used)
}

func TestQuotaServiceRunFailsOpenWhenMeteringFails(t *testing.T) {
	ledger := &memoryLedger{insertErr: errors.New("ledger unavailable")}
	var logs bytes.Buffer
	logger := slog.New(slog.NewJSONHandler(&logs, nil))
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, domain.QuotaPolicy{Location: clock.Location(), TrialScanLimit: 1}, clock.NewSystem(), logger)
	require.NoError(t, err)
	want := domain.Usage{Model: "safe-model", InputTokens: 7, OutputTokens: 3}
	providerErr := errors.New("provider returned a recoverable failure")
	got, err := service.Run(context.Background(), userID, domain.KindScan, "req-safe", func(context.Context) (domain.Usage, domain.Outcome, int64, error) {
		return want, domain.OutcomeError, 5, providerErr
	})
	require.ErrorIs(t, err, providerErr)
	require.Equal(t, want, got)
	require.Contains(t, logs.String(), "ERROR")
	require.Contains(t, logs.String(), "safe-model")
	require.NotContains(t, logs.String(), userID)
	require.Equal(t, 1, strings.Count(logs.String(), "\n"))
}

func TestQuotaServiceRunAllowsOnlyAlreadyInFlightOvershoot(t *testing.T) {
	ledger := &memoryLedger{}
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, domain.QuotaPolicy{Location: clock.Location(), TrialScanLimit: 1}, clock.NewSystem(), slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	gate := make(chan struct{})
	passed := make(chan struct{}, 2)
	var wg sync.WaitGroup
	for i := 0; i < 2; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			_, runErr := service.Run(context.Background(), userID, domain.KindScan, "req-concurrent", func(context.Context) (domain.Usage, domain.Outcome, int64, error) {
				passed <- struct{}{}
				<-gate
				return domain.Usage{Model: "model"}, domain.OutcomeOK, 0, nil
			})
			require.NoError(t, runErr)
		}(i)
	}
	<-passed
	<-passed
	close(gate)
	wg.Wait()
	require.Len(t, ledger.rows, 2)
	called := false
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req-third", func(context.Context) (domain.Usage, domain.Outcome, int64, error) {
		called = true
		return domain.Usage{}, domain.OutcomeOK, 0, nil
	})
	require.ErrorIs(t, err, usecase.ErrQuotaExhausted)
	require.False(t, called)
}

const userID = "0199d4a2-0000-7000-8000-0000000009aa"

type memoryTx struct{ mu sync.Mutex }

func (m *memoryTx) ReadWrite(ctx context.Context, _ string, work tx.Work) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	return work(ctx)
}
func (m *memoryTx) ReadOnly(ctx context.Context, _ string, work tx.Work) error { return work(ctx) }

type accessStub struct{}

func (accessStub) View(context.Context, string) (access.View, error) {
	return access.View{Level: access.LevelTrial}, nil
}

type memoryLedger struct {
	mu        sync.Mutex
	rows      []usecase.UsageRecord
	insertErr error
	locksMu   sync.Mutex
	locks     map[string]*sync.Mutex
	lockCalls map[string]int
	locked    map[string]bool
}

func (l *memoryLedger) LockUser(_ context.Context, user string) error {
	l.locksMu.Lock()
	if l.locks == nil {
		l.locks = make(map[string]*sync.Mutex)
	}
	lock := l.locks[user]
	if lock == nil {
		lock = &sync.Mutex{}
		l.locks[user] = lock
	}
	l.locksMu.Unlock()
	lock.Lock()
	l.locksMu.Lock()
	if l.locked == nil {
		l.locked = make(map[string]bool)
	}
	l.locked[user] = true
	l.locksMu.Unlock()
	l.mu.Lock()
	if l.lockCalls == nil {
		l.lockCalls = make(map[string]int)
	}
	l.lockCalls[user]++
	l.mu.Unlock()
	return nil
}
func (l *memoryLedger) CountOK(_ context.Context, user string, kind domain.Kind, _ *time.Time) (int, error) {
	l.mu.Lock()
	count := 0
	for _, row := range l.rows {
		if row.Kind == kind && row.Outcome == domain.OutcomeOK {
			count++
		}
	}
	l.mu.Unlock()
	l.locksMu.Lock()
	lock := l.locks[user]
	wasLocked := l.locked[user]
	l.locked[user] = false
	l.locksMu.Unlock()
	if wasLocked {
		lock.Unlock()
	}
	return count, nil
}
func (l *memoryLedger) Insert(_ context.Context, row usecase.UsageRecord) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.insertErr != nil {
		return l.insertErr
	}
	l.rows = append(l.rows, row)
	return nil
}
