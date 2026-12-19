package usecase_test

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/aiassisttest"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
)

func TestExtractDocumentXMLDoesNotClaimIdempotencyOrCallProvider(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentXML}
	deps.XML = testXMLParser{draft: validRawDraft()}
	deps.Consent = consentFunc(func(context.Context, string) (string, bool, error) { return "v1", false, nil })
	deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
		t.Fatal("XML must not call the provider")
		return domain.RawDraft{}, domain.Usage{}, nil
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	got, err := service.Extract(context.Background(), usecase.ExtractRequest{UserID: "user", TaxpayerID: "taxpayer", IdempotencyKey: "key", Bytes: []byte("<xml/>"), RequestID: "req"})
	require.NoError(t, err)
	require.Equal(t, "xml", got.Source)
	require.Empty(t, deps.ledger.rows)
	require.Zero(t, deps.idempotency.claims)
}

func TestExtractDocumentRequiresConsentBeforeProvider(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	deps.Consent = consentFunc(func(context.Context, string) (string, bool, error) { return "v1", false, nil })
	deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
		t.Fatal("provider must not be called without consent")
		return domain.RawDraft{}, domain.Usage{}, nil
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	_, err = service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, TaxpayerID: "taxpayer", IdempotencyKey: "key", Bytes: []byte("image"), RequestID: "req"})
	require.ErrorIs(t, err, usecase.ErrConsentRequired)
	require.Empty(t, deps.ledger.rows)
}

func TestExtractReturnsBilledPrimaryDraftAfterDeadlineAndSkipsEscalation(t *testing.T) {
	deps := extractionDeps()
	deps.ProviderTimeout = time.Second
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	var models []string
	deps.Reader = readerFunc(func(ctx context.Context, _ domain.Document, model string, _ []string) (domain.RawDraft, domain.Usage, error) {
		models = append(models, model)
		<-ctx.Done()
		raw := validRawDraft()
		raw.IssuerRFC.Value = "invalid"
		return raw, domain.Usage{Model: model, InputTokens: 10}, nil
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)

	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Millisecond)
	defer cancel()
	got, err := service.Extract(ctx, usecase.ExtractRequest{UserID: userID, TaxpayerID: "taxpayer", IdempotencyKey: "key", Bytes: []byte("image"), RequestID: "req"})

	require.NoError(t, err)
	require.Equal(t, []string{"extract"}, models)
	require.Equal(t, "ai", got.Source)
	require.Nil(t, got.Draft.IssuerRFC.Value)
	require.Len(t, deps.ledger.rows, 1)
	require.Equal(t, domain.OutcomeNotReadable, deps.ledger.rows[0].Outcome)
}

func TestExtractDocumentIdempotencyReplayStopsBeforeProvider(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	deps.Idempotency = &memoryIdempotency{replay: true}
	deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
		t.Fatal("replayed idempotency key must not call provider")
		return domain.RawDraft{}, domain.Usage{}, nil
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	_, err = service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, TaxpayerID: "taxpayer", IdempotencyKey: "key", Bytes: []byte("image"), RequestID: "req"})
	require.ErrorIs(t, err, usecase.ErrIdempotencyConflict)
	require.Empty(t, deps.ledger.rows)
}

func TestExtractDocumentRetriesSameKeyAfterUnavailableProvider(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	providerCalls := 0
	deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
		providerCalls++
		if providerCalls == 1 {
			return domain.RawDraft{}, domain.Usage{}, domain.ErrUnavailable
		}
		return validRawDraft(), domain.Usage{Model: "extract", InputTokens: 1}, nil
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	request := usecase.ExtractRequest{UserID: userID, TaxpayerID: "taxpayer", IdempotencyKey: "retry-key", Bytes: []byte("image"), RequestID: "req"}
	_, err = service.Extract(context.Background(), request)
	require.ErrorIs(t, err, domain.ErrUnavailable)
	_, err = service.Extract(context.Background(), request)
	require.NoError(t, err)
	require.Equal(t, 2, providerCalls)
}

func TestExtractDocumentReleasesClaimAfterProviderPanic(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	providerCalls := 0
	deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
		providerCalls++
		if providerCalls == 1 {
			panic("provider panic")
		}
		return validRawDraft(), domain.Usage{Model: "extract", InputTokens: 1}, nil
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	request := usecase.ExtractRequest{UserID: userID, IdempotencyKey: "panic-key", Bytes: []byte("image"), RequestID: "req"}
	require.Panics(t, func() { _, _ = service.Extract(context.Background(), request) })
	require.Equal(t, 1, deps.idempotency.releases)
	_, err = service.Extract(context.Background(), request)
	require.NoError(t, err)
	require.Equal(t, 2, providerCalls)
}

func TestExtractDocumentReleasesClaimAfterCanceledProviderCall(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	providerCalls := 0
	entered := make(chan struct{})
	deps.Reader = readerFunc(func(ctx context.Context, _ domain.Document, _ string, _ []string) (domain.RawDraft, domain.Usage, error) {
		providerCalls++
		if providerCalls == 1 {
			close(entered)
			<-ctx.Done()
			return domain.RawDraft{}, domain.Usage{Model: "extract"}, ctx.Err()
		}
		return validRawDraft(), domain.Usage{Model: "extract", InputTokens: 1}, nil
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	request := usecase.ExtractRequest{UserID: userID, IdempotencyKey: "cancel-key", Bytes: []byte("image"), RequestID: "req"}
	ctx, cancel := context.WithCancel(context.Background())
	result := make(chan error, 1)
	go func() { _, callErr := service.Extract(ctx, request); result <- callErr }()
	<-entered
	cancel()
	require.Error(t, <-result)
	require.Equal(t, 1, deps.idempotency.releases)
	_, err = service.Extract(context.Background(), request)
	require.NoError(t, err)
	require.Equal(t, 2, providerCalls)
}

func TestExtractDocumentReleasesClaimAfterQuotaDenials(t *testing.T) {
	for _, tc := range []struct {
		name      string
		outcome   domain.Outcome
		wantError error
	}{
		{name: "daily billed cap", outcome: domain.OutcomeError},
		{name: "success quota", outcome: domain.OutcomeOK, wantError: usecase.ErrQuotaExhausted},
	} {
		t.Run(tc.name, func(t *testing.T) {
			deps := extractionDeps()
			deps.Inspector = testInspector{kind: domain.DocumentJPEG}
			if tc.name == "daily billed cap" {
				deps.ledger.rows = append(deps.ledger.rows, usecase.UsageRecord{UserID: userID, Kind: domain.KindAdvice, Outcome: tc.outcome})
				deps.ledger.times = append(deps.ledger.times, time.Date(2026, 12, 12, 10, 0, 0, 0, clock.Location()))
				quota, quotaErr := usecase.NewQuotaService(&memoryTx{}, deps.ledger, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{
					Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10, TrialDailyCallLimit: 1, PaidDailyCallLimit: 100,
				}, clock.NewFixed(time.Date(2026, 12, 12, 10, 0, 0, 0, clock.Location())), slog.New(slog.DiscardHandler))
				require.NoError(t, quotaErr)
				deps.Quota = quota
			} else {
				for i := 0; i < 10; i++ {
					deps.ledger.rows = append(deps.ledger.rows, usecase.UsageRecord{UserID: userID, Kind: domain.KindScan, Outcome: domain.OutcomeOK})
					deps.ledger.times = append(deps.ledger.times, time.Date(2026, 12, 12, 10, 0, 0, 0, clock.Location()))
				}
			}
			providerCalls := 0
			deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
				providerCalls++
				return validRawDraft(), domain.Usage{Model: "extract", InputTokens: 1}, nil
			})
			service, err := usecase.NewExtractor(deps.ExtractorDependencies)
			require.NoError(t, err)
			request := usecase.ExtractRequest{UserID: userID, IdempotencyKey: "quota-key", Bytes: []byte("image"), RequestID: "req"}
			_, err = service.Extract(context.Background(), request)
			if tc.wantError != nil {
				require.ErrorIs(t, err, tc.wantError)
			} else {
				var limited *usecase.ErrRateLimited
				require.ErrorAs(t, err, &limited)
			}
			require.Equal(t, 0, providerCalls)
			require.Equal(t, 1, deps.idempotency.releases)
			deps.ledger.rows = nil
			deps.ledger.times = nil
			_, err = service.Extract(context.Background(), request)
			require.NoError(t, err)
			require.Equal(t, 1, providerCalls)
		})
	}
}

func TestInFlightLimiterConcurrentCallsAreBoundedPerUser(t *testing.T) {
	limiter := usecase.NewInFlightLimiter(2)
	providerEntered := make(chan string, 8)
	attempted := make(chan struct{}, 7)
	releaseProvider := make(chan struct{})
	type result struct {
		user string
		err  error
	}
	results := make(chan result, 8)
	var wg sync.WaitGroup
	callProvider := func(user string) {
		defer wg.Done()
		release, err := limiter.Acquire(user)
		attempted <- struct{}{}
		if err == nil {
			defer release()
			providerEntered <- user
			<-releaseProvider
		}
		results <- result{user: user, err: err}
	}
	for i := 0; i < 6; i++ {
		wg.Add(1)
		go callProvider(userID)
	}
	wg.Add(1)
	go callProvider("other-user")
	admittedByUser := map[string]int{}
	for len(admittedByUser) == 0 || admittedByUser[userID] < 2 || admittedByUser["other-user"] < 1 {
		admittedByUser[<-providerEntered]++
	}
	for i := 0; i < 7; i++ {
		<-attempted
	}
	close(releaseProvider)
	wg.Wait()
	close(results)
	counts := map[string]int{}
	limited := map[string]int{}
	for got := range results {
		if got.err == nil {
			counts[got.user]++
			continue
		}
		var rateLimited *usecase.ErrRateLimited
		require.ErrorAs(t, got.err, &rateLimited)
		limited[got.user]++
	}
	require.Equal(t, 2, counts[userID])
	require.Equal(t, 1, counts["other-user"])
	require.Equal(t, 4, limited[userID])
	require.Zero(t, limited["other-user"])
	release, err := limiter.Acquire(userID)
	require.NoError(t, err, "admission works after all provider calls release")
	release()
	release, err = limiter.Acquire("other-user")
	require.NoError(t, err)
	release()
}

func TestExtractDocumentSuccessfulKeyConflictsWithoutProviderRetry(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	providerCalls := 0
	deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
		providerCalls++
		return validRawDraft(), domain.Usage{Model: "extract", InputTokens: 1}, nil
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	request := usecase.ExtractRequest{UserID: userID, TaxpayerID: "taxpayer", IdempotencyKey: "success-key", Bytes: []byte("image"), RequestID: "req"}
	_, err = service.Extract(context.Background(), request)
	require.NoError(t, err)
	_, err = service.Extract(context.Background(), request)
	require.ErrorIs(t, err, usecase.ErrIdempotencyConflict)
	require.Equal(t, 1, providerCalls)
}

func TestExtractDocumentKeepsClaimAfterBilledProviderWhenResultValidationFails(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	providerCalls := 0
	deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
		providerCalls++
		return validRawDraft(), domain.Usage{Model: "extract", InputTokens: 1}, nil
	})
	deps.RFCs = rfcOwnershipFunc(func(context.Context, string, string) (bool, error) {
		return false, errors.New("taxpayer RFC lookup failed")
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	request := usecase.ExtractRequest{UserID: userID, IdempotencyKey: "billed-key", Bytes: []byte("image"), RequestID: "req"}
	_, err = service.Extract(context.Background(), request)
	require.Error(t, err)
	require.Len(t, deps.ledger.rows, 1, "provider use must be metered")
	require.Zero(t, deps.idempotency.releases, "a billed provider result keeps its claim")
	_, err = service.Extract(context.Background(), request)
	require.ErrorIs(t, err, usecase.ErrIdempotencyConflict)
	require.Equal(t, 1, providerCalls)
}

func TestExtractDocumentReleaseFailureLogsWarningAndReturnsOriginalError(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	originalErr := domain.ErrUnavailable
	deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
		return domain.RawDraft{}, domain.Usage{}, originalErr
	})
	var logs bytes.Buffer
	deps.Logger = slog.New(slog.NewJSONHandler(&logs, nil))
	idem := &memoryIdempotency{releaseErr: errors.New("release unavailable")}
	deps.Idempotency = idem
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	_, err = service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, TaxpayerID: "taxpayer", IdempotencyKey: "private-key", Bytes: []byte("secret-document"), RequestID: "req"})
	require.ErrorIs(t, err, originalErr)
	require.Contains(t, logs.String(), "WARN")
	require.NotContains(t, logs.String(), "private-key")
	require.NotContains(t, logs.String(), "secret-document")
	require.Equal(t, 1, idem.releases)
}

func TestExtractDocumentEscalationRecordsTwoCallsAndOneSuccessfulQuota(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	invalid := validRawDraft()
	invalid.IssuedOn.Value = "2027-01-01"
	reader := &aiassisttest.SequenceReader{Responses: []aiassisttest.ReadResponse{
		{Draft: invalid, Usage: domain.Usage{Model: "extract", InputTokens: 1}},
		{Draft: validRawDraft(), Usage: domain.Usage{Model: "escalate", InputTokens: 1}},
	}}
	deps.Reader = reader
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	got, err := service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, TaxpayerID: "taxpayer", IdempotencyKey: "key", Bytes: []byte("image"), RequestID: "req"})
	require.NoError(t, err)
	require.Equal(t, []string{"extract", "escalate"}, reader.Models)
	require.Equal(t, []domain.Outcome{domain.OutcomeNotReadable, domain.OutcomeOK}, []domain.Outcome{deps.ledger.rows[0].Outcome, deps.ledger.rows[1].Outcome})
	require.Equal(t, 1, got.Quota.Scans.Used)
}

func TestExtractDocumentReturnsLowConfidenceAfterInvalidEscalation(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentJPEG}
	invalid := validRawDraft()
	invalid.IssuedOn.Value = "2027-01-01"
	deps.Reader = &aiassisttest.SequenceReader{Responses: []aiassisttest.ReadResponse{{Draft: invalid, Usage: domain.Usage{Model: "model", InputTokens: 1}}}}
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	got, err := service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, TaxpayerID: "taxpayer", IdempotencyKey: "key", Bytes: []byte("image"), RequestID: "req"})
	require.NoError(t, err)
	require.LessOrEqual(t, got.Draft.IssuedOn.Confidence, 0.3)
	require.Equal(t, 1.0, got.Draft.IssuerRFC.Confidence)
	require.Contains(t, extractionWarningCodes(got.Warnings), "date_in_future")
	require.Equal(t, domain.OutcomeNotReadable, deps.ledger.rows[1].Outcome)
}

func TestExtractDocumentEscalationLowersConfidenceOnlyOnFailingFields(t *testing.T) {
	for _, tt := range []struct {
		name       string
		change     func(*domain.RawDraft)
		confidence func(domain.Draft) float64
	}{
		{name: "date", change: func(raw *domain.RawDraft) { raw.IssuedOn.Value = "2027-01-01" }, confidence: func(draft domain.Draft) float64 { return draft.IssuedOn.Confidence }},
		{name: "issuer RFC", change: func(raw *domain.RawDraft) { raw.IssuerRFC.Value = "invalid" }, confidence: func(draft domain.Draft) float64 { return draft.IssuerRFC.Confidence }},
		{name: "issuer name", change: func(raw *domain.RawDraft) { raw.IssuerName.Value = strings.Repeat("x", 301) }, confidence: func(draft domain.Draft) float64 { return draft.IssuerName.Confidence }},
		{name: "receiver RFC", change: func(raw *domain.RawDraft) { raw.ReceiverRFC.Value = "invalid" }, confidence: func(draft domain.Draft) float64 { return draft.ReceiverRFC.Confidence }},
		{name: "receiver name", change: func(raw *domain.RawDraft) { raw.ReceiverName.Value = strings.Repeat("x", 301) }, confidence: func(draft domain.Draft) float64 { return draft.ReceiverName.Confidence }},
		{name: "UUID", change: func(raw *domain.RawDraft) { raw.CFDIUUID.Value = "invalid" }, confidence: func(draft domain.Draft) float64 { return draft.CFDIUUID.Confidence }},
		{name: "payment method", change: func(raw *domain.RawDraft) { raw.PaymentMethod.Value = "barter" }, confidence: func(draft domain.Draft) float64 { return draft.PaymentMethod.Confidence }},
		{name: "subtotal", change: func(raw *domain.RawDraft) { raw.SubtotalCents.Value = -2 }, confidence: func(draft domain.Draft) float64 { return draft.SubtotalCents.Confidence }},
		{name: "IVA", change: func(raw *domain.RawDraft) { raw.IVACents.Value = -2 }, confidence: func(draft domain.Draft) float64 { return draft.IVACents.Confidence }},
		{name: "ISR retention", change: func(raw *domain.RawDraft) { raw.ISRWithheldCents.Value = -2 }, confidence: func(draft domain.Draft) float64 { return draft.ISRWithheldCents.Confidence }},
		{name: "IVA retention", change: func(raw *domain.RawDraft) { raw.IVAWithheldCents.Value = -2 }, confidence: func(draft domain.Draft) float64 { return draft.IVAWithheldCents.Confidence }},
		{name: "total", change: func(raw *domain.RawDraft) { raw.TotalCents.Value = 0 }, confidence: func(draft domain.Draft) float64 { return draft.TotalCents.Confidence }},
	} {
		t.Run(tt.name, func(t *testing.T) {
			deps := extractionDeps()
			deps.Inspector = testInspector{kind: domain.DocumentJPEG}
			deps.Reader = readerFunc(func(_ context.Context, _ domain.Document, model string, _ []string) (domain.RawDraft, domain.Usage, error) {
				raw := validRawDraft()
				tt.change(&raw)
				return raw, domain.Usage{Model: model, InputTokens: 1}, nil
			})
			service, err := usecase.NewExtractor(deps.ExtractorDependencies)
			require.NoError(t, err)
			got, err := service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, IdempotencyKey: "key", Bytes: []byte("image"), RequestID: "req"})
			require.NoError(t, err)
			require.Len(t, deps.ledger.rows, 2)
			require.LessOrEqual(t, tt.confidence(got.Draft), 0.3)
			if tt.name == "receiver name" {
				require.Equal(t, 1.0, got.Draft.IssuerName.Confidence, "unaffected fields keep their confidence")
			} else {
				require.Equal(t, 1.0, got.Draft.ReceiverName.Confidence, "unaffected fields keep their confidence")
			}
		})
	}
}

func TestInFlightLimiterRejectsRequestsAbovePerUserLimit(t *testing.T) {
	limiter := usecase.NewInFlightLimiter(2)
	releaseFirst, err := limiter.Acquire(userID)
	require.NoError(t, err)
	releaseSecond, err := limiter.Acquire(userID)
	require.NoError(t, err)
	_, err = limiter.Acquire(userID)
	var limited *usecase.ErrRateLimited
	require.ErrorAs(t, err, &limited)
	require.Equal(t, time.Second, limited.RetryAfter)
	releaseFirst()
	releaseSecond()
}

func TestExtractDocumentMapsUploadErrors(t *testing.T) {
	for _, tt := range []struct {
		name      string
		kind      domain.DocumentKind
		inspector testInspector
		want      error
	}{
		{name: "unsupported sniff", inspector: testInspector{sniffErr: domain.ErrUnsupportedFile}, want: domain.ErrUnsupportedFile},
		{name: "oversized check", kind: domain.DocumentJPEG, inspector: testInspector{kind: domain.DocumentJPEG, checkErr: domain.ErrPayloadTooLarge}, want: domain.ErrPayloadTooLarge},
	} {
		t.Run(tt.name, func(t *testing.T) {
			deps := extractionDeps()
			deps.Inspector = tt.inspector
			service, err := usecase.NewExtractor(deps.ExtractorDependencies)
			require.NoError(t, err)
			_, err = service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, Bytes: []byte("x")})
			require.ErrorIs(t, err, tt.want)
		})
	}
}

func TestExtractDocumentMapsProviderSentinelsAndLogsNoProviderText(t *testing.T) {
	for _, tt := range []struct {
		name        string
		providerErr error
		wantError   error
		wantOutcome domain.Outcome
	}{
		{name: "unreadable", providerErr: domain.ErrNotReadable, wantError: domain.ErrNotReadable, wantOutcome: domain.OutcomeNotReadable},
		{name: "refused", providerErr: domain.ErrRefused, wantError: domain.ErrNotReadable, wantOutcome: domain.OutcomeRefused},
		{name: "unavailable", providerErr: domain.ErrUnavailable, wantError: domain.ErrUnavailable, wantOutcome: domain.OutcomeError},
		{name: "misconfigured", providerErr: errors.New("credential-secret"), wantError: domain.ErrUnavailable, wantOutcome: domain.OutcomeError},
	} {
		t.Run(tt.name, func(t *testing.T) {
			deps := extractionDeps()
			deps.Inspector = testInspector{kind: domain.DocumentJPEG}
			providerErr := tt.providerErr
			if tt.name == "misconfigured" {
				providerErr = fmt.Errorf("%w: credential-secret", domain.ErrProviderMisconfigured)
			}
			deps.Reader = readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
				return domain.RawDraft{}, domain.Usage{Model: "extract"}, providerErr
			})
			var logs bytes.Buffer
			deps.Logger = slog.New(slog.NewTextHandler(&logs, nil))
			service, err := usecase.NewExtractor(deps.ExtractorDependencies)
			require.NoError(t, err)
			_, err = service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, IdempotencyKey: "key", Bytes: []byte("image"), RequestID: "req"})
			require.ErrorIs(t, err, tt.wantError)
			require.Len(t, deps.ledger.rows, 1)
			require.Equal(t, tt.wantOutcome, deps.ledger.rows[0].Outcome)
			require.NotContains(t, logs.String(), "credential-secret")
			if tt.name == "misconfigured" {
				require.Contains(t, logs.String(), "ERROR")
			}
		})
	}
}

func TestExtractDocumentWarnsWhenNoCallerRFCMatches(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentXML}
	deps.XML = testXMLParser{draft: validRawDraft()}
	deps.RFCs = rfcOwnershipFunc(func(context.Context, string, string) (bool, error) { return false, nil })
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	got, err := service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, Bytes: []byte("<xml/>")})
	require.NoError(t, err)
	require.Equal(t, "unknown", got.Direction)
	require.Contains(t, extractionWarningCodes(got.Warnings), "not_my_rfc")
}

func TestExtractDocumentClassifiesOwnedIssuerAsIncome(t *testing.T) {
	deps := extractionDeps()
	deps.Inspector = testInspector{kind: domain.DocumentXML}
	deps.XML = testXMLParser{draft: validRawDraft()}
	deps.RFCs = rfcOwnershipFunc(func(_ context.Context, _ string, rfc string) (bool, error) {
		return rfc == "GOMA800101AB6", nil
	})
	service, err := usecase.NewExtractor(deps.ExtractorDependencies)
	require.NoError(t, err)
	got, err := service.Extract(context.Background(), usecase.ExtractRequest{UserID: userID, Bytes: []byte("<xml/>")})
	require.NoError(t, err)
	require.Equal(t, "income", got.Direction)
	require.NotContains(t, extractionWarningCodes(got.Warnings), "not_my_rfc")
}

type extractionTestDeps struct {
	usecase.ExtractorDependencies
	ledger      *memoryLedger
	idempotency *memoryIdempotency
}

func extractionDeps() extractionTestDeps {
	ledger := &memoryLedger{}
	idempotency := &memoryIdempotency{}
	return extractionTestDeps{ledger: ledger, idempotency: idempotency, ExtractorDependencies: usecase.ExtractorDependencies{
		Tx: &memoryTx{}, Inspector: testInspector{}, XML: testXMLParser{}, Consent: consentFunc(func(context.Context, string) (string, bool, error) { return "v1", true, nil }),
		Idempotency: idempotency, Limiter: usecase.NewInFlightLimiter(2), Quota: newQuotaServiceForExtraction(ledger),
		Reader: readerFunc(func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
			return validRawDraft(), domain.Usage{Model: "extract", InputTokens: 1}, nil
		}),
		Catalog: catalogFunc(func(context.Context, string) ([]string, error) { return []string{"services"}, nil }), RFCs: rfcOwnershipFunc(func(_ context.Context, _ string, rfc string) (bool, error) { return rfc == "ABC010101AB1", nil }),
		ExtractModel: "extract", EscalationModel: "escalate", Prices: domain.PriceTable{"extract": {Input: 1}}, Clock: clock.NewFixed(time.Date(2026, 12, 12, 10, 0, 0, 0, clock.Location())), Logger: slog.New(slog.DiscardHandler),
	}}
}

func newQuotaServiceForExtraction(ledger usecase.QuotaLedger) *usecase.QuotaService {
	service, err := usecase.NewQuotaService(&memoryTx{}, ledger, accessStub{}, consentReaderStub{}, domain.QuotaPolicy{Location: clock.Location(), TrialScanLimit: 10, TrialAdviceLimit: 10, TrialDailyCallLimit: 30, PaidDailyCallLimit: 100}, clock.NewFixed(time.Date(2026, 12, 12, 10, 0, 0, 0, clock.Location())), slog.New(slog.DiscardHandler))
	if err != nil {
		panic(err)
	}
	return service
}

type testInspector struct {
	kind       domain.DocumentKind
	sniffErr   error
	checkErr   error
	prepareErr error
}

func (f testInspector) Sniff(context.Context, []byte) (domain.DocumentKind, error) {
	return f.kind, f.sniffErr
}
func (f testInspector) Check(context.Context, domain.DocumentKind, []byte) error { return f.checkErr }
func (f testInspector) Prepare(_ context.Context, kind domain.DocumentKind, data []byte) (domain.Document, error) {
	return domain.Document{Kind: kind, Bytes: data}, f.prepareErr
}

type testXMLParser struct{ draft domain.RawDraft }

func (f testXMLParser) Parse([]byte) (domain.RawDraft, error) { return f.draft, nil }

type consentFunc func(context.Context, string) (string, bool, error)

func (f consentFunc) ConsentState(ctx context.Context, user string) (string, bool, error) {
	return f(ctx, user)
}

type readerFunc func(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error)

func (f readerFunc) Read(ctx context.Context, doc domain.Document, model string, codes []string) (domain.RawDraft, domain.Usage, error) {
	return f(ctx, doc, model, codes)
}

type catalogFunc func(context.Context, string) ([]string, error)

func (f catalogFunc) Codes(ctx context.Context, userID string) ([]string, error) {
	return f(ctx, userID)
}

type rfcOwnershipFunc func(context.Context, string, string) (bool, error)

func (f rfcOwnershipFunc) Owns(ctx context.Context, user, rfc string) (bool, error) {
	return f(ctx, user, rfc)
}

type memoryIdempotency struct {
	claims     int
	releases   int
	lastKind   string
	replay     bool
	releaseErr error
	claimed    bool
}

func (m *memoryIdempotency) Claim(_ context.Context, _ string, kind string, _ [32]byte, _ time.Time) (bool, error) {
	m.claims++
	m.lastKind = kind
	if m.replay || m.claimed {
		return false, nil
	}
	m.claimed = true
	return true, nil
}

func (m *memoryIdempotency) Release(context.Context, string, string, [32]byte) error {
	m.releases++
	if m.releaseErr != nil {
		return m.releaseErr
	}
	m.claimed = false
	return nil
}

func validRawDraft() domain.RawDraft {
	return domain.RawDraft{
		IssuedOn: domain.StringField{Value: "2026-12-11", Confidence: 1}, IssuerRFC: domain.StringField{Value: "GOMA800101AB6", Confidence: 1}, IssuerName: domain.StringField{Value: "Proveedor", Confidence: 1},
		ReceiverRFC: domain.StringField{Value: "ABC010101AB1", Confidence: 1}, ReceiverName: domain.StringField{Value: "Cliente", Confidence: 1}, CFDIUUID: domain.StringField{Value: "550e8400-e29b-41d4-a716-446655440000", Confidence: 1},
		PaymentMethod: domain.StringField{Value: "cash", Confidence: 1}, SubtotalCents: domain.CentsField{Value: 10000, Confidence: 1}, IVACents: domain.CentsField{Value: 1600, Confidence: 1},
		ISRWithheldCents: domain.CentsField{Value: 0, Confidence: 1}, IVAWithheldCents: domain.CentsField{Value: 0, Confidence: 1}, TotalCents: domain.CentsField{Value: 11600, Confidence: 1},
		SuggestedCategoryCode: domain.StringField{Value: "services", Confidence: 1},
	}
}

func extractionWarningCodes(warnings []domain.Warning) []string {
	codes := make([]string, 0, len(warnings))
	for _, warning := range warnings {
		codes = append(codes, warning.Code)
	}
	return codes
}
