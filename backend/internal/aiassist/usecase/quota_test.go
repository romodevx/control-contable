package usecase_test

import (
	"context"
	"errors"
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
	service, err := usecase.NewQuotaService(memoryTx{}, ledger, accessStub{}, domain.QuotaPolicy{
		TrialScanLimit: 1, TrialAdviceLimit: 1, PaidScanLimit: 2, PaidAdviceLimit: 2,
	}, clock.NewFixed(time.Date(2026, 12, 11, 10, 0, 0, 0, clock.Location())))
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
	service, err := usecase.NewQuotaService(memoryTx{}, ledger, accessStub{}, domain.QuotaPolicy{TrialScanLimit: 1}, clock.NewSystem())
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

const userID = "0199d4a2-0000-7000-8000-0000000009aa"

type memoryTx struct{}

func (memoryTx) ReadWrite(ctx context.Context, _ string, work tx.Work) error { return work(ctx) }
func (memoryTx) ReadOnly(ctx context.Context, _ string, work tx.Work) error  { return work(ctx) }

type accessStub struct{}

func (accessStub) View(context.Context, string) (access.View, error) {
	return access.View{Level: access.LevelTrial}, nil
}

type memoryLedger struct {
	mu   sync.Mutex
	rows []usecase.UsageRecord
}

func (l *memoryLedger) LockUser(context.Context, string) error {
	return nil
}
func (l *memoryLedger) CountOK(_ context.Context, _ string, kind domain.Kind, _ *time.Time) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	count := 0
	for _, row := range l.rows {
		if row.Kind == kind && row.Outcome == domain.OutcomeOK {
			count++
		}
	}
	return count, nil
}
func (l *memoryLedger) Insert(_ context.Context, row usecase.UsageRecord) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.rows = append(l.rows, row)
	return nil
}
