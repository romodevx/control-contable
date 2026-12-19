package usecase_test

import (
	"context"
	"errors"
	"log/slog"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

const consentVersion = "2026-12-v2"

func TestConsentServiceAcceptsCurrentVersionIdempotently(t *testing.T) {
	store := &memoryConsentStore{}
	service, err := usecase.NewConsentService(&memoryTx{}, store, consentVersion, consentTestClock())
	require.NoError(t, err)

	require.NoError(t, service.Accept(context.Background(), userID, consentVersion))
	require.NoError(t, service.Accept(context.Background(), userID, consentVersion))

	var current string
	var accepted bool
	err = (&memoryTx{}).ReadOnly(context.Background(), userID, func(ctx context.Context) error {
		var err error
		current, accepted, err = service.ConsentState(ctx, userID)
		return err
	})
	require.NoError(t, err)
	require.Equal(t, consentVersion, current)
	require.True(t, accepted)
	require.Equal(t, 1, store.accepts)
}

func TestConsentServiceRejectsStaleVersion(t *testing.T) {
	service, err := usecase.NewConsentService(&memoryTx{}, &memoryConsentStore{}, consentVersion, consentTestClock())
	require.NoError(t, err)

	err = service.Accept(context.Background(), userID, "old-version")
	var appError *apperr.Error
	require.True(t, errors.As(err, &appError))
	require.Equal(t, apperr.CodeValidationFailed, appError.Code)
	require.Equal(t, []apperr.FieldError{{Field: "version", Code: "consent_version_stale", Message: "Accept the current AI notice version."}}, appError.Fields)
}

func TestConsentServiceWithdrawsConsentIdempotentlyAndAllowsReacceptance(t *testing.T) {
	now := clock.NewFixed(time.Date(2026, 12, 18, 10, 0, 0, 0, time.UTC)).Now()
	tests := []struct {
		name string
		run  func(t *testing.T, service *usecase.ConsentService, store *memoryConsentStore)
	}{
		{
			name: "withdraw makes consent not accepted",
			run: func(t *testing.T, service *usecase.ConsentService, store *memoryConsentStore) {
				require.NoError(t, service.Accept(context.Background(), userID, consentVersion))
				require.NoError(t, service.Withdraw(context.Background(), userID))
				_, accepted, err := service.ConsentState(context.Background(), userID)
				require.NoError(t, err)
				require.False(t, accepted)
				require.Equal(t, now, store.withdrawnAt)
			},
		},
		{
			name: "withdrawing twice is safe",
			run: func(t *testing.T, service *usecase.ConsentService, _ *memoryConsentStore) {
				require.NoError(t, service.Withdraw(context.Background(), userID))
				require.NoError(t, service.Withdraw(context.Background(), userID))
			},
		},
		{
			name: "withdraw then accept again is accepted",
			run: func(t *testing.T, service *usecase.ConsentService, _ *memoryConsentStore) {
				require.NoError(t, service.Accept(context.Background(), userID, consentVersion))
				require.NoError(t, service.Withdraw(context.Background(), userID))
				require.NoError(t, service.Accept(context.Background(), userID, consentVersion))
				_, accepted, err := service.ConsentState(context.Background(), userID)
				require.NoError(t, err)
				require.True(t, accepted)
			},
		},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			store := &memoryConsentStore{}
			service, err := usecase.NewConsentService(&memoryTx{}, store, consentVersion, clock.NewFixed(now))
			require.NoError(t, err)
			test.run(t, service, store)
		})
	}
}

func TestIdempotencyClaimReusesKeysOnlyAfter24Hours(t *testing.T) {
	store := &memoryIdempotencyStore{}
	now := time.Date(2026, 12, 12, 10, 0, 0, 0, time.UTC)
	claimed, err := store.Claim(context.Background(), userID, "extract", [32]byte{1}, now)
	require.NoError(t, err)
	require.True(t, claimed)

	claimed, err = store.Claim(context.Background(), userID, "extract", [32]byte{1}, now.Add(23*time.Hour))
	require.NoError(t, err)
	require.False(t, claimed)

	claimed, err = store.Claim(context.Background(), userID, "extract", [32]byte{1}, now.Add(24*time.Hour))
	require.NoError(t, err)
	require.True(t, claimed)
}

type memoryConsentStore struct {
	accepted    map[string]bool
	accepts     int
	withdrawnAt time.Time
}

func (s *memoryConsentStore) HasAccepted(_ context.Context, user string, version domain.ConsentVersion) (bool, error) {
	return s.accepted[user+":"+string(version)], nil
}

func (s *memoryConsentStore) Accept(_ context.Context, user string, version domain.ConsentVersion) error {
	if s.accepted == nil {
		s.accepted = make(map[string]bool)
	}
	key := user + ":" + string(version)
	if !s.accepted[key] {
		s.accepted[key] = true
		s.accepts++
	}
	return nil
}

func (s *memoryConsentStore) Withdraw(_ context.Context, user string, at time.Time) error {
	if s.accepted == nil {
		return nil
	}
	key := user + ":" + consentVersion
	if s.accepted[key] {
		s.accepted[key] = false
		s.withdrawnAt = at
	}
	return nil
}

type memoryIdempotencyStore struct {
	rows map[string]time.Time
}

func (s *memoryIdempotencyStore) Claim(_ context.Context, user, kind string, hash [32]byte, now time.Time) (bool, error) {
	if s.rows == nil {
		s.rows = make(map[string]time.Time)
	}
	key := user + ":" + kind + string(hash[:])
	if created, exists := s.rows[key]; exists && created.After(now.Add(-24*time.Hour)) {
		return false, nil
	}
	s.rows[key] = now
	return true, nil
}

var _ tx.Manager = (*memoryTx)(nil)

// Regression: State used to overwrite the consent fields with the counters.
func TestQuotaServiceStateIncludesConsent(t *testing.T) {
	store := &memoryConsentStore{}
	consent, err := usecase.NewConsentService(&memoryTx{}, store, consentVersion, consentTestClock())
	require.NoError(t, err)
	service, err := usecase.NewQuotaService(&memoryTx{}, &memoryLedger{}, accessStub{}, consent, domain.QuotaPolicy{
		Location: clock.Location(), TrialScanLimit: 1, TrialAdviceLimit: 1, PaidScanLimit: 2, PaidAdviceLimit: 2,
	}, clock.NewFixed(time.Date(2026, 12, 11, 10, 0, 0, 0, clock.Location())), slog.New(slog.DiscardHandler))
	require.NoError(t, err)

	before, err := service.State(context.Background(), userID)
	require.NoError(t, err)
	require.Equal(t, consentVersion, before.ConsentVersion)
	require.False(t, before.ConsentAccepted)

	require.NoError(t, consent.Accept(context.Background(), userID, consentVersion))
	after, err := service.State(context.Background(), userID)
	require.NoError(t, err)
	require.True(t, after.ConsentAccepted)
}

func consentTestClock() clock.Clock {
	return clock.NewFixed(time.Date(2026, 12, 18, 10, 0, 0, 0, time.UTC))
}
