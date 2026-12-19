package domain_test

import (
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
)

func TestQuotaPolicySummary(t *testing.T) {
	loc, err := time.LoadLocation("America/Mexico_City")
	require.NoError(t, err)
	policy := domain.QuotaPolicy{Location: loc, TrialScanLimit: 1, TrialAdviceLimit: 2, PaidScanLimit: 3, PaidAdviceLimit: 4}
	now := time.Date(2026, 12, 11, 12, 0, 0, 0, time.UTC)
	_, _, reset, upgrade := policy.Summary(domain.AccessPro, 3, 0, now)
	require.False(t, upgrade)
	require.Equal(t, time.Date(2027, 1, 1, 0, 0, 0, 0, loc), *reset)
	_, _, reset, upgrade = policy.Summary(domain.AccessTrial, 1, 0, now)
	require.True(t, upgrade)
	require.Nil(t, reset)
	_, _, _, upgrade = policy.Summary(domain.AccessTrial, 0, 2, now)
	require.True(t, upgrade)
	_, _, _, upgrade = policy.Summary(domain.AccessReadOnly, 0, 0, now)
	require.True(t, upgrade)
}

func TestQuotaPolicyWindow(t *testing.T) {
	policy := domain.QuotaPolicy{Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300}
	tests := []struct {
		name       string
		level      domain.AccessLevel
		now        string
		since      string
		resetsAt   string
		resetIsNil bool
	}{
		{name: "trial lifetime", level: domain.AccessTrial, now: "2026-06-01T12:00:00-06:00", since: "0001-01-01T00:00:00Z", resetIsNil: true},
		{name: "pro just before Mexico midnight", level: domain.AccessPro, now: "2026-03-31T23:59:59-06:00", since: "2026-03-01T00:00:00-06:00", resetsAt: "2026-04-01T00:00:00-06:00"},
		{name: "comp at Mexico midnight", level: domain.AccessComp, now: "2026-04-01T00:00:00-06:00", since: "2026-04-01T00:00:00-06:00", resetsAt: "2026-05-01T00:00:00-06:00"},
		{name: "December to January", level: domain.AccessPro, now: "2026-12-31T23:59:59-06:00", since: "2026-12-01T00:00:00-06:00", resetsAt: "2027-01-01T00:00:00-06:00"},
		{name: "read only", level: domain.AccessReadOnly, now: "2026-04-10T10:00:00-06:00", resetIsNil: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			now, err := time.Parse(time.RFC3339, tt.now)
			require.NoError(t, err)
			since, resetsAt := policy.Window(tt.level, now)
			if tt.since == "0001-01-01T00:00:00Z" {
				require.Nil(t, since)
			} else if tt.since != "" {
				want, err := time.Parse(time.RFC3339, tt.since)
				require.NoError(t, err)
				require.True(t, want.Equal(*since))
			}
			if tt.resetIsNil {
				require.Nil(t, resetsAt)
				return
			}
			want, err := time.Parse(time.RFC3339, tt.resetsAt)
			require.NoError(t, err)
			require.True(t, want.Equal(*resetsAt))
			require.Equal(t, clock.ZoneName, resetsAt.Location().String())
		})
	}
}

func TestQuotaPolicyLimitAndState(t *testing.T) {
	policy := domain.QuotaPolicy{Location: clock.Location(), TrialScanLimit: 7, TrialAdviceLimit: 8, PaidScanLimit: 270, PaidAdviceLimit: 280}
	assertions := []struct {
		level domain.AccessLevel
		kind  domain.Kind
		limit int
	}{
		{domain.AccessTrial, domain.KindScan, 7}, {domain.AccessTrial, domain.KindAdvice, 8},
		{domain.AccessPro, domain.KindScan, 270}, {domain.AccessComp, domain.KindAdvice, 280},
		{domain.AccessReadOnly, domain.KindScan, 0},
	}
	for _, tc := range assertions {
		require.Equal(t, tc.limit, policy.Limit(tc.level, tc.kind))
	}
	reset := time.Date(2027, 1, 1, 0, 0, 0, 0, clock.Location())
	state := domain.State{Used: 10, Limit: 10, ResetsAt: &reset, UpgradeRequired: true}
	require.Equal(t, 10, state.Used)
	require.True(t, state.UpgradeRequired)
}

func TestQuotaPolicyDailyCallLimitAndQuotaState(t *testing.T) {
	policy := domain.QuotaPolicy{Location: clock.Location(), TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, TrialScanLimit: 10}
	require.Equal(t, 30, policy.DailyCallLimit(domain.AccessTrial))
	require.Equal(t, 100, policy.DailyCallLimit(domain.AccessComp))
	require.Zero(t, policy.DailyCallLimit(domain.AccessReadOnly))

	state := policy.QuotaState(domain.AccessTrial, domain.KindScan, 10, time.Date(2026, 12, 12, 10, 0, 0, 0, clock.Location()))
	require.Equal(t, 10, state.Used)
	require.Equal(t, 10, state.Limit)
	require.True(t, state.UpgradeRequired)
	require.Nil(t, state.ResetsAt)
}
