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
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

func TestQuotaServiceRunMetersOnlySuccessAndRejectsAtLimit(t *testing.T) {
	ledger := &memoryLedger{}
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{Location: clock.Location(),
		TrialScanLimit: 1, TrialAdviceLimit: 1, PaidScanLimit: 2, PaidAdviceLimit: 2, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100,
	}, clock.NewFixed(time.Date(2026, 12, 11, 10, 0, 0, 0, clock.Location())), slog.New(slog.DiscardHandler))
	require.NoError(t, err)

	usage := domain.Usage{Model: "test-model", InputTokens: 4, OutputTokens: 2}
	got, err := service.Run(context.Background(), userID, domain.KindScan, "req-ok", func(context.Context) (usecase.ProviderResult, error) {
		return usecase.ProviderResult{Usage: usage, Outcome: domain.OutcomeOK, CostMicroUSD: 5}, nil
	})
	require.NoError(t, err)
	require.Equal(t, usage, got)

	called := false
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req-denied", func(context.Context) (usecase.ProviderResult, error) {
		called = true
		return usecase.ProviderResult{Usage: usage, Outcome: domain.OutcomeOK, CostMicroUSD: 5}, nil
	})
	require.ErrorIs(t, err, usecase.ErrQuotaExhausted)
	require.False(t, called, "quota refusal must happen before provider access")
	require.Len(t, ledger.rows, 1)
}

func TestQuotaServiceQuotaExhaustionCarriesPolicyReset(t *testing.T) {
	now := time.Date(2026, 12, 12, 10, 0, 0, 0, clock.Location())
	ledger := &memoryLedger{rows: makeUsageRows(1, domain.KindScan, domain.OutcomeOK), times: []time.Time{now}}
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{level: access.LevelPro}, consentReaderStub{}, domain.QuotaPolicy{
		Location: clock.Location(), PaidScanLimit: 1, PaidAdviceLimit: 2, PaidDailyCallLimit: 100,
	}, clock.NewFixed(now), slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req", func(context.Context) (usecase.ProviderResult, error) {
		t.Fatal("provider must not run after quota exhaustion")
		return usecase.ProviderResult{}, nil
	})
	require.ErrorIs(t, err, usecase.ErrQuotaExhausted)
	var exhausted *usecase.QuotaExhaustedError
	require.ErrorAs(t, err, &exhausted)
	want := time.Date(2027, 1, 1, 0, 0, 0, 0, clock.Location())
	require.Equal(t, &want, exhausted.ResetsAt)
}

func TestQuotaServiceRunRecordsFailureWithoutConsumingQuota(t *testing.T) {
	ledger := &memoryLedger{}
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{Location: clock.Location(), TrialScanLimit: 1, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100}, testClock(), slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	providerErr := errors.New("provider unavailable")
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req-fail", func(context.Context) (usecase.ProviderResult, error) {
		return usecase.ProviderResult{Usage: domain.Usage{Model: "model"}, Outcome: domain.OutcomeError}, providerErr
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
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{Location: clock.Location(), TrialScanLimit: 1, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100}, testClock(), logger)
	require.NoError(t, err)
	want := domain.Usage{Model: "safe-model", InputTokens: 7, OutputTokens: 3}
	providerErr := errors.New("provider returned a recoverable failure")
	got, err := service.Run(context.Background(), userID, domain.KindScan, "req-safe", func(context.Context) (usecase.ProviderResult, error) {
		return usecase.ProviderResult{Usage: want, Outcome: domain.OutcomeError, CostMicroUSD: 5}, providerErr
	})
	require.ErrorIs(t, err, providerErr)
	require.Equal(t, want, got)
	require.Contains(t, logs.String(), "ERROR")
	require.Contains(t, logs.String(), `"event":"ai_metering_failed"`)
	require.Contains(t, logs.String(), `"severity":"ERROR"`)
	require.Contains(t, logs.String(), "safe-model")
	require.NotContains(t, logs.String(), userID)
	require.Equal(t, 1, strings.Count(logs.String(), "\n"))
}

func TestQuotaServiceRunAllowsOnlyAlreadyInFlightOvershoot(t *testing.T) {
	ledger := &memoryLedger{}
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{Location: clock.Location(), TrialScanLimit: 1, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100}, testClock(), slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	gate := make(chan struct{})
	passed := make(chan struct{}, 2)
	var wg sync.WaitGroup
	for i := 0; i < 2; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			_, runErr := service.Run(context.Background(), userID, domain.KindScan, "req-concurrent", func(context.Context) (usecase.ProviderResult, error) {
				passed <- struct{}{}
				<-gate
				return usecase.ProviderResult{Usage: domain.Usage{Model: "model"}, Outcome: domain.OutcomeOK}, nil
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
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req-third", func(context.Context) (usecase.ProviderResult, error) {
		called = true
		return usecase.ProviderResult{Outcome: domain.OutcomeOK}, nil
	})
	require.ErrorIs(t, err, usecase.ErrQuotaExhausted)
	require.False(t, called)
}

func TestQuotaServiceRunRejectsReadOnlyAndUsesPaidLimit(t *testing.T) {
	for _, tt := range []struct {
		name            string
		level           access.Level
		used            int
		want            error
		wantRateLimited bool
	}{
		{name: "read only has no success quota", level: access.LevelReadOnly, want: usecase.ErrQuotaExhausted},
		{name: "pro paid limit remains available", level: access.LevelPro, used: 3},
	} {
		t.Run(tt.name, func(t *testing.T) {
			ledger := &memoryLedger{rows: makeUsageRows(tt.used, domain.KindScan, domain.OutcomeOK)}
			service := newQuotaService(t, ledger, accessStub{level: tt.level}, clock.NewFixed(time.Date(2026, 12, 11, 10, 0, 0, 0, clock.Location())))
			called := false
			_, err := service.Run(context.Background(), userID, domain.KindScan, "req", func(context.Context) (usecase.ProviderResult, error) {
				called = true
				return usecase.ProviderResult{Outcome: domain.OutcomeOK}, nil
			})
			if tt.wantRateLimited {
				var limited *usecase.ErrRateLimited
				require.ErrorAs(t, err, &limited)
				require.Greater(t, limited.RetryAfter, time.Duration(0))
				require.False(t, called)
				return
			}
			if tt.want != nil {
				require.ErrorIs(t, err, tt.want)
				require.False(t, called)
				return
			}
			require.NoError(t, err)
			require.True(t, called)
		})
	}
}

func TestQuotaServiceDailyWindowUsesPolicyLocationForUTCClock(t *testing.T) {
	utc := time.FixedZone("UTC", 0)
	now := time.Date(2026, 12, 12, 12, 0, 0, 0, utc)
	previousLocalDay := time.Date(2026, 12, 12, 3, 0, 0, 0, utc)
	ledger := &memoryLedger{
		rows:  []usecase.UsageRecord{{Kind: domain.KindAdvice, Outcome: domain.OutcomeError}},
		times: []time.Time{previousLocalDay},
	}
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{level: access.LevelTrial}, consentReaderStub{}, domain.QuotaPolicy{
		Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10, TrialDailyCallLimit: 1,
	}, clock.NewFixed(now), slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	called := false
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req", func(context.Context) (usecase.ProviderResult, error) {
		called = true
		return usecase.ProviderResult{Outcome: domain.OutcomeOK}, nil
	})
	require.NoError(t, err, "a call before policy-local midnight is outside today's billed window")
	require.True(t, called)
}

func TestQuotaServiceRunRejectsAtDailyBilledCallLimitBeforeProvider(t *testing.T) {
	now := time.Date(2026, 12, 12, 23, 59, 0, 0, clock.Location())
	ledger := &memoryLedger{rows: []usecase.UsageRecord{{Kind: domain.KindAdvice, Outcome: domain.OutcomeError}}, times: []time.Time{now}}
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{level: access.LevelTrial}, consentReaderStub{}, domain.QuotaPolicy{
		Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10, TrialDailyCallLimit: 1,
	}, clock.NewFixed(now), slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	called := false
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req", func(context.Context) (usecase.ProviderResult, error) {
		called = true
		return usecase.ProviderResult{Outcome: domain.OutcomeOK}, nil
	})
	var limited *usecase.ErrRateLimited
	require.ErrorAs(t, err, &limited)
	require.Equal(t, time.Minute, limited.RetryAfter)
	require.False(t, called)
}

func TestQuotaServiceRunEnforcesDailyCostCapsBeforeProvider(t *testing.T) {
	now := time.Date(2026, 12, 12, 23, 30, 0, 0, clock.Location())
	for _, tt := range []struct {
		name       string
		userSpend  int64
		global     int64
		kind       domain.Kind
		wantGlobal bool
		wantDenied bool
	}{
		{name: "under user and global caps allows", kind: domain.KindAdvice},
		{name: "user cap refuses", kind: domain.KindAdvice, userSpend: 490_001, wantDenied: true},
		{name: "global cap refuses", kind: domain.KindAdvice, global: 19_990_001, wantGlobal: true, wantDenied: true},
		{name: "scan reserves primary and escalation attempts", kind: domain.KindScan, wantDenied: true},
	} {
		t.Run(tt.name, func(t *testing.T) {
			ledger := &memoryLedger{userCost: tt.userSpend, globalCost: tt.global}
			service := newCostQuotaService(t, ledger, clock.NewFixed(now))
			called := false
			_, err := service.Run(context.Background(), userID, tt.kind, "req", func(context.Context) (usecase.ProviderResult, error) {
				called = true
				return usecase.ProviderResult{Usage: domain.Usage{Model: "haiku"}, Outcome: domain.OutcomeOK, CostMicroUSD: 1}, nil
			})
			if tt.wantDenied {
				require.Error(t, err)
				require.False(t, called)
				require.Empty(t, ledger.rows, "refused cost checks do not record successful usage")
				if tt.wantGlobal {
					require.ErrorIs(t, err, usecase.ErrGlobalCostCapReached)
				} else {
					var limited *usecase.ErrRateLimited
					require.ErrorAs(t, err, &limited)
					require.Equal(t, time.Minute*30, limited.RetryAfter)
				}
				return
			}
			require.NoError(t, err)
			require.True(t, called)
		})
	}
}

func TestQuotaServiceCostCapBoundaries(t *testing.T) {
	for _, tc := range []struct {
		name        string
		kind        domain.Kind
		cap         int64
		userSpend   int64
		globalSpend int64
		global      bool
		wantDenied  bool
	}{
		{name: "user exact cap is allowed", kind: domain.KindAdvice, cap: 500_000, userSpend: 490_000},
		{name: "user cap plus one is refused", kind: domain.KindAdvice, cap: 500_000, userSpend: 490_001, wantDenied: true},
		{name: "global exact cap is allowed", kind: domain.KindAdvice, cap: 20_000_000, globalSpend: 19_990_000, global: true},
		{name: "global cap plus one is refused", kind: domain.KindAdvice, cap: 20_000_000, globalSpend: 19_990_001, global: true, wantDenied: true},
		{name: "scan exact cap is allowed", kind: domain.KindScan, cap: 700_000, userSpend: 100_000},
		{name: "scan cap plus one is refused", kind: domain.KindScan, cap: 700_000, userSpend: 100_001, wantDenied: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			userCap, globalCap := tc.cap, int64(20_000_000)
			if tc.global {
				userCap, globalCap = 500_000, tc.cap
			}
			ledger := &memoryLedger{userCost: tc.userSpend, globalCost: tc.globalSpend}
			service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{
				Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10, TrialDailyCallLimit: 100,
				UserDailyCostCapMicroUSD: userCap, GlobalDailyCostCapMicroUSD: globalCap,
				ScanReservationMicroUSD: 600_000, AdviceReservationMicroUSD: 10_000,
			}, testClock(), slog.New(slog.DiscardHandler))
			require.NoError(t, err)
			_, err = service.Run(context.Background(), userID, tc.kind, "boundary", func(context.Context) (usecase.ProviderResult, error) {
				return usecase.ProviderResult{Outcome: domain.OutcomeOK}, nil
			})
			if tc.wantDenied {
				require.Error(t, err)
				return
			}
			require.NoError(t, err)
		})
	}
}

func TestQuotaServiceRunRefusesZeroCostReservationWithUnavailable(t *testing.T) {
	service, err := usecase.NewQuotaService(&memoryTx{}, &memoryLedger{}, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{
		Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10, TrialDailyCallLimit: 100,
		UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000,
	}, testClock(), slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	called := false
	_, err = service.Run(context.Background(), userID, domain.KindAdvice, "unpriced", func(context.Context) (usecase.ProviderResult, error) {
		called = true
		return usecase.ProviderResult{Outcome: domain.OutcomeOK}, nil
	})
	require.ErrorIs(t, err, usecase.ErrCostReservationUnavailable)
	require.False(t, called)
	var apiErr *apperr.Error
	require.ErrorAs(t, err, &apiErr)
	require.Equal(t, apperr.CodeUpstreamUnavailable, apiErr.Code)
}

func TestQuotaServiceGlobalCapRefusalLogsOncePerMexicoCityDay(t *testing.T) {
	now := time.Date(2026, 12, 12, 23, 58, 0, 0, clock.Location())
	clk := &mutableClock{now: now}
	ledger := &memoryLedger{globalCost: 20_000_000}
	var logs bytes.Buffer
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{
		Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10, TrialDailyCallLimit: 100,
		UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000,
		ScanReservationMicroUSD: 600_000, AdviceReservationMicroUSD: 10_000,
	}, clk, slog.New(slog.NewJSONHandler(&logs, nil)))
	require.NoError(t, err)
	for range 2 {
		_, err := service.Run(context.Background(), userID, domain.KindAdvice, "global-cap", func(context.Context) (usecase.ProviderResult, error) {
			t.Fatal("provider must not run after global cap refusal")
			return usecase.ProviderResult{}, nil
		})
		require.ErrorIs(t, err, usecase.ErrGlobalCostCapReached)
	}
	require.Equal(t, 1, strings.Count(logs.String(), "ai_global_cost_cap_reached"))
	require.Contains(t, logs.String(), `"level":"ERROR"`)
	require.Contains(t, logs.String(), `"severity":"ERROR"`)
	clk.now = now.Add(time.Minute)
	_, err = service.Run(context.Background(), userID, domain.KindAdvice, "global-cap-next-day", func(context.Context) (usecase.ProviderResult, error) {
		t.Fatal("provider must not run after global cap refusal")
		return usecase.ProviderResult{}, nil
	})
	require.ErrorIs(t, err, usecase.ErrGlobalCostCapReached)
	require.Equal(t, 1, strings.Count(logs.String(), "ai_global_cost_cap_reached"), "same Mexico City date logs only once")
	clk.now = time.Date(2026, 12, 13, 0, 1, 0, 0, clock.Location())
	_, err = service.Run(context.Background(), userID, domain.KindAdvice, "global-cap-new-day", func(context.Context) (usecase.ProviderResult, error) {
		t.Fatal("provider must not run after global cap refusal")
		return usecase.ProviderResult{}, nil
	})
	require.ErrorIs(t, err, usecase.ErrGlobalCostCapReached)
	require.Equal(t, 2, strings.Count(logs.String(), "ai_global_cost_cap_reached"))
}

type mutableClock struct{ now time.Time }

func (c *mutableClock) Now() time.Time { return c.now }

func TestQuotaServiceDailyCostUsesMexicoCityDayBoundary(t *testing.T) {
	for _, tt := range []struct {
		name       string
		now        time.Time
		spendAt    time.Time
		spend      int64
		wantDenied bool
	}{
		{name: "spend before local midnight counts", now: time.Date(2026, 12, 12, 23, 59, 0, 0, clock.Location()), spendAt: time.Date(2026, 12, 12, 23, 58, 0, 0, clock.Location()), spend: 490_001, wantDenied: true},
		{name: "previous local day is excluded", now: time.Date(2026, 12, 13, 0, 1, 0, 0, clock.Location()), spendAt: time.Date(2026, 12, 12, 23, 58, 0, 0, clock.Location()), spend: 490_001},
	} {
		t.Run(tt.name, func(t *testing.T) {
			ledger := &memoryLedger{rows: []usecase.UsageRecord{{CostMicroUSD: tt.spend}}, times: []time.Time{tt.spendAt}}
			service := newCostQuotaService(t, ledger, clock.NewFixed(tt.now))
			called := false
			_, err := service.Run(context.Background(), userID, domain.KindAdvice, "req", func(context.Context) (usecase.ProviderResult, error) {
				called = true
				return usecase.ProviderResult{Outcome: domain.OutcomeOK}, nil
			})
			if tt.wantDenied {
				require.Error(t, err)
				require.False(t, called)
				return
			}
			require.NoError(t, err)
			require.True(t, called)
		})
	}
}

func newCostQuotaService(t *testing.T, ledger *memoryLedger, clk clock.Clock) *usecase.QuotaService {
	t.Helper()
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{
		Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10,
		TrialDailyCallLimit: 100, UserDailyCostCapMicroUSD: 500_000, GlobalDailyCostCapMicroUSD: 20_000_000,
		ScanReservationMicroUSD: 600_000, AdviceReservationMicroUSD: 10_000,
	}, clk, slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	return service
}

func TestQuotaServiceDailyBilledWindowUsesMexicoCityMidnight(t *testing.T) {
	for _, tt := range []struct {
		name       string
		now        time.Time
		rowAt      time.Time
		wantDenied bool
	}{
		{
			name:       "23:30 local counts today's billed call",
			now:        time.Date(2026, 12, 12, 23, 30, 0, 0, clock.Location()),
			rowAt:      time.Date(2026, 12, 12, 23, 0, 0, 0, clock.Location()),
			wantDenied: true,
		},
		{
			name:  "00:30 local starts a new billed-call day",
			now:   time.Date(2026, 12, 13, 0, 30, 0, 0, clock.Location()),
			rowAt: time.Date(2026, 12, 12, 23, 30, 0, 0, clock.Location()),
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			ledger := &memoryLedger{rows: []usecase.UsageRecord{{Kind: domain.KindAdvice, Outcome: domain.OutcomeError}}, times: []time.Time{tt.rowAt}}
			service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{level: access.LevelTrial}, consentReaderStub{}, domain.QuotaPolicy{
				Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10, TrialDailyCallLimit: 1,
			}, clock.NewFixed(tt.now), slog.New(slog.DiscardHandler))
			require.NoError(t, err)
			called := false
			_, err = service.Run(context.Background(), userID, domain.KindScan, "req", func(context.Context) (usecase.ProviderResult, error) {
				called = true
				return usecase.ProviderResult{Outcome: domain.OutcomeOK}, nil
			})
			if tt.wantDenied {
				var limited *usecase.ErrRateLimited
				require.ErrorAs(t, err, &limited)
				require.False(t, called)
				return
			}
			require.NoError(t, err)
			require.True(t, called)
		})
	}
}

func TestQuotaServiceRunRecordsEveryProviderCall(t *testing.T) {
	ledger := &memoryLedger{}
	service := newQuotaService(t, ledger, accessStub{level: access.LevelTrial}, testClock())
	_, err := service.Run(context.Background(), userID, domain.KindScan, "req", func(context.Context) (usecase.ProviderResult, error) {
		return usecase.ProviderResult{Calls: []usecase.CallRecord{
			{Usage: domain.Usage{Model: "haiku"}, Outcome: domain.OutcomeNotReadable},
			{Usage: domain.Usage{Model: "sonnet"}, Outcome: domain.OutcomeOK},
		}}, nil
	})
	require.NoError(t, err)
	require.Len(t, ledger.rows, 2)
	require.Equal(t, domain.OutcomeNotReadable, ledger.rows[0].Outcome)
	require.Equal(t, domain.OutcomeOK, ledger.rows[1].Outcome)
}

func TestQuotaServicePassesLevelWindowToLedger(t *testing.T) {
	now := time.Date(2026, 12, 11, 10, 0, 0, 0, clock.Location())
	lastMonth := now.AddDate(0, -1, 0)
	for _, tt := range []struct {
		level access.Level
		want  int
	}{
		{level: access.LevelPro, want: 0},
		{level: access.LevelTrial, want: 1},
	} {
		t.Run(string(tt.level), func(t *testing.T) {
			ledger := &memoryLedger{rows: []usecase.UsageRecord{{Kind: domain.KindScan, Outcome: domain.OutcomeOK}}, times: []time.Time{lastMonth}}
			service := newQuotaService(t, ledger, accessStub{level: tt.level}, clock.NewFixed(now))
			quota, err := service.State(context.Background(), userID)
			require.NoError(t, err)
			require.Equal(t, tt.want, quota.Scans.Used)
		})
	}
}

func TestQuotaServiceCheckPropagatesDependencyErrors(t *testing.T) {
	for _, tt := range []struct {
		name       string
		accessErr  error
		countErr   error
		lockErr    error
		wantReason string
	}{
		{name: "access", accessErr: errors.New("access unavailable"), wantReason: "read access"},
		{name: "count", countErr: errors.New("ledger unavailable"), wantReason: "count quota"},
		{name: "lock", lockErr: errors.New("lock unavailable"), wantReason: "lock quota"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			ledger := &memoryLedger{countErr: tt.countErr, lockErr: tt.lockErr}
			service := newQuotaService(t, ledger, accessStub{level: access.LevelTrial, err: tt.accessErr}, testClock())
			_, err := service.Run(context.Background(), userID, domain.KindScan, "req", func(context.Context) (usecase.ProviderResult, error) {
				t.Fatal("provider callback must not run")
				return usecase.ProviderResult{Outcome: domain.OutcomeError}, nil
			})
			require.ErrorContains(t, err, tt.wantReason)
		})
	}
}

func TestNewQuotaServiceRejectsNilDependencies(t *testing.T) {
	for _, name := range []string{"tx", "ledger", "access", "consent", "clock", "location", "logger"} {
		t.Run(name, func(t *testing.T) {
			var txm tx.Manager = &memoryTx{}
			var ledger usecase.QuotaLedger = &memoryLedger{}
			var accessView usecase.AccessView = accessStub{}
			var consent usecase.ConsentReader = consentReaderStub{}
			var clk clock.Clock
			clk = testClock()
			policy := domain.QuotaPolicy{Location: clock.Location(), TrialDailyCallLimit: 30, PaidDailyCallLimit: 100}
			logger := slog.New(slog.DiscardHandler)
			switch name {
			case "tx":
				txm = nil
			case "ledger":
				ledger = nil
			case "access":
				accessView = nil
			case "consent":
				consent = nil
			case "clock":
				clk = nil
			case "location":
				policy.Location = nil
			case "logger":
				logger = nil
			}
			_, err := usecase.NewQuotaService(txm, ledger, accessView, consent, policy, clk, logger)
			require.ErrorIs(t, err, usecase.ErrMissingQuotaDependency)
		})
	}
}

func TestQuotaServiceRunCoercesInvalidOutcomeToError(t *testing.T) {
	ledger := &memoryLedger{}
	service := newQuotaService(t, ledger, accessStub{level: access.LevelTrial}, testClock())
	_, err := service.Run(context.Background(), userID, domain.KindScan, "req", func(context.Context) (usecase.ProviderResult, error) {
		return usecase.ProviderResult{Outcome: domain.Outcome("bogus")}, nil
	})
	require.NoError(t, err)
	require.Equal(t, domain.OutcomeError, ledger.rows[0].Outcome)
}

func TestQuotaServiceRunRejectsUnknownKindAndNilCallback(t *testing.T) {
	service := newQuotaService(t, &memoryLedger{}, accessStub{}, testClock())
	_, err := service.Run(context.Background(), userID, domain.Kind("unknown"), "req", func(context.Context) (usecase.ProviderResult, error) {
		t.Fatal("unknown kind must not call provider")
		return usecase.ProviderResult{Outcome: domain.OutcomeError}, nil
	})
	require.ErrorContains(t, err, "unknown quota kind")
	_, err = service.Run(context.Background(), userID, domain.KindScan, "req", nil)
	require.ErrorContains(t, err, "nil quota operation")
}

func newQuotaService(t *testing.T, ledger *memoryLedger, accessView accessStub, clk clock.Clock) *usecase.QuotaService {
	t.Helper()
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessView, consentReaderStub{}, domain.QuotaPolicy{Location: clock.Location(), TrialScanLimit: 2, TrialAdviceLimit: 2, PaidScanLimit: 5, PaidAdviceLimit: 5, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100}, clk, slog.New(slog.DiscardHandler))
	require.NoError(t, err)
	return service
}

func testClock() clock.Clock {
	return clock.NewFixed(time.Date(2026, 12, 11, 10, 0, 0, 0, clock.Location()))
}

func makeUsageRows(count int, kind domain.Kind, outcome domain.Outcome) []usecase.UsageRecord {
	rows := make([]usecase.UsageRecord, count)
	for i := range rows {
		rows[i] = usecase.UsageRecord{Kind: kind, Outcome: outcome}
	}
	return rows
}

const userID = "0199d4a2-0000-7000-8000-0000000009aa"

type memoryTx struct{ mu sync.Mutex }

func (m *memoryTx) ReadWrite(ctx context.Context, _ string, work tx.Work) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	return work(ctx)
}
func (m *memoryTx) ReadOnly(ctx context.Context, _ string, work tx.Work) error { return work(ctx) }

type accessStub struct {
	level access.Level
	err   error
}

type consentReaderStub struct{}

func (consentReaderStub) ConsentState(context.Context, string) (string, bool, error) {
	return "2026-12-v2", false, nil
}

func (a accessStub) View(context.Context, string) (access.View, error) {
	level := a.level
	if level == "" {
		level = access.LevelTrial
	}
	return access.View{Level: level}, a.err
}

type memoryLedger struct {
	mu         sync.Mutex
	rows       []usecase.UsageRecord
	times      []time.Time
	insertErr  error
	countErr   error
	lockErr    error
	userCost   int64
	globalCost int64
	locksMu    sync.Mutex
	locks      map[string]*sync.Mutex
	lockCalls  map[string]int
	locked     map[string]bool
}

func (l *memoryLedger) LockUser(_ context.Context, user string) error {
	if l.lockErr != nil {
		return l.lockErr
	}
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
func (l *memoryLedger) CountOK(_ context.Context, user string, kind domain.Kind, since *time.Time) (int, error) {
	if l.countErr != nil {
		return 0, l.countErr
	}
	l.mu.Lock()
	count := 0
	for i, row := range l.rows {
		at := time.Time{}
		if i < len(l.times) {
			at = l.times[i]
		}
		if row.Kind == kind && row.Outcome == domain.OutcomeOK && (since == nil || !at.Before(*since)) {
			count++
		}
	}
	l.mu.Unlock()
	l.locksMu.Lock()
	lock := l.locks[user]
	wasLocked := l.locked[user]
	if l.locked != nil {
		l.locked[user] = false
	}
	l.locksMu.Unlock()
	if wasLocked {
		lock.Unlock()
	}
	return count, nil
}
func (l *memoryLedger) CountBilledSince(_ context.Context, user string, since time.Time) (int, error) {
	l.mu.Lock()
	count := 0
	for i := range l.rows {
		if i >= len(l.times) || !l.times[i].Before(since) {
			count++
		}
	}
	l.mu.Unlock()
	l.unlockUser(user)
	return count, nil
}

func (l *memoryLedger) unlockUser(user string) {
	l.locksMu.Lock()
	lock := l.locks[user]
	wasLocked := l.locked[user]
	if l.locked != nil {
		l.locked[user] = false
	}
	l.locksMu.Unlock()
	if wasLocked {
		lock.Unlock()
	}
}
func (l *memoryLedger) CostSince(_ context.Context, _ string, since time.Time) (int64, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	total := l.userCost
	for i, row := range l.rows {
		if row.CostMicroUSD > 0 && (i >= len(l.times) || !l.times[i].Before(since)) {
			total += row.CostMicroUSD
		}
	}
	return total, nil
}
func (l *memoryLedger) GlobalCostOn(_ context.Context, day time.Time) (int64, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	total := l.globalCost
	for i, row := range l.rows {
		if row.CostMicroUSD > 0 && (i >= len(l.times) || !l.times[i].Before(day)) {
			total += row.CostMicroUSD
		}
	}
	return total, nil
}
func (l *memoryLedger) Insert(_ context.Context, row usecase.UsageRecord) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.insertErr != nil {
		return l.insertErr
	}
	l.rows = append(l.rows, row)
	l.times = append(l.times, testClock().Now())
	return nil
}
