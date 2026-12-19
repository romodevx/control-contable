package usecase_test

import (
	"context"
	"errors"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	taxpayerdomain "github.com/romodevx/control-contable/backend/internal/taxpayers/domain"
)

type activitySearchFake struct{ items []usecase.ActivityCandidate }

func (f activitySearchFake) TopN(_ context.Context, _ string, n int) ([]usecase.ActivityCandidate, error) {
	if len(f.items) > n {
		return f.items[:n], nil
	}
	return f.items, nil
}

type taxpayerLabelSanitizer struct{}

func (taxpayerLabelSanitizer) SanitizeLabel(raw string) (string, error) {
	return taxpayerdomain.SanitizeEconomicActivityLabel(raw)
}

type activitySuggestionFake struct {
	result []usecase.ActivityClassification
	usage  domain.Usage
	err    error
	Calls  int
}

func (f *activitySuggestionFake) SuggestActivities(context.Context, string, []string, string) ([]usecase.ActivityClassification, domain.Usage, error) {
	f.Calls++
	return f.result, f.usage, f.err
}

func newActivitySuggester(t *testing.T, base extractionTestDeps, search activitySearchFake, model *activitySuggestionFake) *usecase.ActivitySuggester {
	t.Helper()
	service, _ := newActivitySuggesterWithLogs(t, base, search, model)
	return service
}

func newActivitySuggesterWithLogs(t *testing.T, base extractionTestDeps, search activitySearchFake, model *activitySuggestionFake) (*usecase.ActivitySuggester, func() string) {
	t.Helper()
	var logs strings.Builder
	logger := slog.New(slog.NewTextHandler(&logs, nil))
	service, err := usecase.NewActivitySuggester(usecase.ActivitySuggestionDependencies{
		Tx: base.Tx, Consent: base.Consent, Idempotency: base.Idempotency, Limiter: base.Limiter,
		Quota: base.Quota, Search: search, Sanitizer: taxpayerLabelSanitizer{}, Classifier: model, Model: "haiku", Prices: domain.PriceTable{"haiku": {Input: 1}},
		Clock: clock.NewFixed(time.Date(2026, 12, 19, 10, 0, 0, 0, clock.Location())), Logger: logger, Timeout: time.Second,
	})
	require.NoError(t, err)
	return service, logs.String
}

func TestActivitySuggestionReturnsOnlySanitizedDatabaseBackedCandidates(t *testing.T) {
	base := extractionDeps()
	search := activitySearchFake{items: []usecase.ActivityCandidate{
		{Code: "621", Description: "Servicios profesionales y técnicos"},
		{Code: "622", Description: "Otra actividad"},
	}}
	model := &activitySuggestionFake{result: []usecase.ActivityClassification{
		{Code: "621", Label: "  Disen\u0303o\u200b web  ", Confidence: .92},
		{Code: "622", Label: "  Disen\u0303o web  ", Confidence: .91},
		{Code: "unknown", Label: "Never return this", Confidence: .99},
	}}
	service := newActivitySuggester(t, base, search, model)
	got, err := service.Suggest(context.Background(), usecase.ActivitySuggestionRequest{
		UserID: "user-1", IdempotencyKey: "request-1", Description: "Diseño de páginas web",
	})
	require.NoError(t, err)
	require.Len(t, got.Suggestions, 1)
	require.Equal(t, "622", got.Suggestions[0].Code)
	require.Equal(t, "Otra actividad", got.Suggestions[0].SATDescription)
	require.Equal(t, "Diseño web", got.Suggestions[0].Label)
	require.Equal(t, .91, got.Suggestions[0].Confidence)
	require.Equal(t, domain.KindActivity, base.ledger.rows[0].Kind)
	require.Equal(t, "activity-suggestion-v1", base.ledger.rows[0].PromptVersion)
}

func TestActivitySuggestionWithNoCandidatesReturnsNoMatchWithoutProvider(t *testing.T) {
	base := extractionDeps()
	model := &activitySuggestionFake{}
	service := newActivitySuggester(t, base, activitySearchFake{}, model)
	request := usecase.ActivitySuggestionRequest{
		UserID: "user-1", IdempotencyKey: "request-empty", Description: "unmatched description",
	}
	_, err := service.Suggest(context.Background(), request)
	require.ErrorIs(t, err, usecase.ErrNoActivityMatch)
	require.Empty(t, model.Calls)
	require.Equal(t, 1, base.idempotency.claims)
}

func TestActivitySuggestionWithNoUsableModelCodesReturnsNoMatch(t *testing.T) {
	base := extractionDeps()
	search := activitySearchFake{items: []usecase.ActivityCandidate{{Code: "621", Description: "Servicios profesionales"}}}
	model := &activitySuggestionFake{result: []usecase.ActivityClassification{{Code: "unknown", Label: "No catalog match", Confidence: .9}}}
	service := newActivitySuggester(t, base, search, model)
	_, err := service.Suggest(context.Background(), usecase.ActivitySuggestionRequest{
		UserID: "user-1", IdempotencyKey: "invalid-model-code", Description: "Consultoría de negocios",
	})
	require.ErrorIs(t, err, usecase.ErrNoActivityMatch)
	require.Equal(t, 1, model.Calls)
	require.Len(t, base.ledger.rows, 1)
}

func TestActivitySuggestionDoesNotLogDescriptionOrModelLabel(t *testing.T) {
	base := extractionDeps()
	search := activitySearchFake{items: []usecase.ActivityCandidate{{Code: "621", Description: "Servicios profesionales"}}}
	model := &activitySuggestionFake{result: []usecase.ActivityClassification{{Code: "621", Label: "Privado del cliente", Confidence: .8}}}
	service, logs := newActivitySuggesterWithLogs(t, base, search, model)
	_, err := service.Suggest(context.Background(), usecase.ActivitySuggestionRequest{
		UserID: "user-1", IdempotencyKey: "request-log", Description: "Private input text for test",
	})
	require.NoError(t, err)
	require.NotContains(t, logs(), "Private input text for test")
	require.NotContains(t, logs(), "Privado del cliente")
}

func TestActivitySuggestionReusedKeyConflictsWithoutReplayingResponse(t *testing.T) {
	base := extractionDeps()
	search := activitySearchFake{items: []usecase.ActivityCandidate{{Code: "621", Description: "Servicios profesionales"}}}
	model := &activitySuggestionFake{result: []usecase.ActivityClassification{{Code: "621", Label: "Diseño web", Confidence: .8}}}
	service := newActivitySuggester(t, base, search, model)
	request := usecase.ActivitySuggestionRequest{UserID: "user-1", IdempotencyKey: "replay-key", Description: "Diseño de páginas web"}
	_, err := service.Suggest(context.Background(), request)
	require.NoError(t, err)
	_, err = service.Suggest(context.Background(), request)
	require.ErrorIs(t, err, usecase.ErrIdempotencyConflict)
	require.Equal(t, 1, model.Calls)
}

func TestActivitySuggestionHasNoSeparateSuccessBudget(t *testing.T) {
	base := extractionDeps()
	for range 5 {
		base.ledger.rows = append(base.ledger.rows, usecase.UsageRecord{UserID: "user-1", Kind: domain.KindActivity, Outcome: domain.OutcomeOK})
		base.ledger.times = append(base.ledger.times, time.Date(2026, 12, 19, 10, 0, 0, 0, clock.Location()))
	}
	model := &activitySuggestionFake{result: []usecase.ActivityClassification{{Code: "621", Label: "Consultoría", Confidence: .8}}}
	service := newActivitySuggester(t, base, activitySearchFake{items: []usecase.ActivityCandidate{{Code: "621", Description: "Servicios profesionales"}}}, model)
	_, err := service.Suggest(context.Background(), usecase.ActivitySuggestionRequest{
		UserID: "user-1", IdempotencyKey: "budget-exhausted", Description: "Consultoría de negocios",
	})
	require.NoError(t, err)
	require.Equal(t, 1, model.Calls)
}

func TestActivitySuggestionSharedDailyBilledCapIsRateLimited(t *testing.T) {
	base := extractionDeps()
	for range 30 {
		base.ledger.rows = append(base.ledger.rows, usecase.UsageRecord{
			UserID: "user-1", Kind: domain.KindAdvice, Usage: domain.Usage{Model: "haiku", InputTokens: 1}, Outcome: domain.OutcomeError,
		})
		base.ledger.times = append(base.ledger.times, time.Date(2026, 12, 19, 10, 0, 0, 0, clock.Location()))
	}
	model := &activitySuggestionFake{}
	service := newActivitySuggester(t, base, activitySearchFake{items: []usecase.ActivityCandidate{{Code: "621", Description: "Servicios profesionales"}}}, model)
	_, err := service.Suggest(context.Background(), usecase.ActivitySuggestionRequest{
		UserID: "user-1", IdempotencyKey: "shared-cap", Description: "Consultoría de negocios",
	})
	var apiErr *apperr.Error
	require.ErrorAs(t, err, &apiErr)
	require.Equal(t, apperr.CodeRateLimited, apiErr.Code)
	require.Zero(t, model.Calls)
}

func TestActivitySuggestionProviderTimeoutIsUnavailableAndMetered(t *testing.T) {
	base := extractionDeps()
	model := &activitySuggestionFake{err: context.DeadlineExceeded}
	service := newActivitySuggester(t, base, activitySearchFake{items: []usecase.ActivityCandidate{{Code: "621", Description: "Servicios profesionales"}}}, model)
	_, err := service.Suggest(context.Background(), usecase.ActivitySuggestionRequest{
		UserID: "user-1", IdempotencyKey: "timeout", Description: "Consultoría de negocios",
	})
	require.ErrorIs(t, err, domain.ErrUnavailable)
	require.Equal(t, 1, model.Calls)
	require.Len(t, base.ledger.rows, 1)
	require.Equal(t, domain.OutcomeError, base.ledger.rows[0].Outcome)
	require.False(t, errors.Is(err, usecase.ErrQuotaExhausted))
}
