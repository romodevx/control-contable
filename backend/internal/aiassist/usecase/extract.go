package usecase

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

var (
	// ErrConsentRequired identifies a user without current AI consent.
	ErrConsentRequired = errors.New("aiassist: current consent required")
	// ErrIdempotencyConflict identifies an extraction key already claimed within 24 hours.
	ErrIdempotencyConflict = errors.New("aiassist: idempotency key already used")
	// ErrMissingExtractionDependency identifies invalid extraction service wiring.
	ErrMissingExtractionDependency = errors.New("aiassist: missing extraction dependency")
)

const idempotencyReleaseTimeout = 5 * time.Second
const postCallReadTimeout = 3 * time.Second

// ExtractRequest describes one in-memory document extraction.
type ExtractRequest struct {
	UserID         string
	TaxpayerID     string
	IdempotencyKey string
	Bytes          []byte
	RequestID      string
}

// Extraction is a validated draft and the quota state returned to the caller.
type Extraction struct {
	Source    string
	Direction string
	Draft     domain.Draft
	Warnings  []domain.Warning
	Quota     Quota
}

// ExtractorDependencies wires the extraction orchestration without importing infrastructure.
type ExtractorDependencies struct {
	Tx              tx.Manager
	Inspector       DocumentInspector
	XML             XMLParser
	Consent         ConsentReader
	Idempotency     IdempotencyStore
	Limiter         *InFlightLimiter
	Quota           *QuotaService
	Reader          DocumentReader
	Catalog         CategoryCatalog
	RFCs            RFCOwnership
	ExtractModel    string
	EscalationModel string
	ProviderTimeout time.Duration
	Prices          domain.PriceTable
	Clock           clock.Clock
	Logger          *slog.Logger
}

// Extractor coordinates XML and AI document paths.
type Extractor struct{ deps ExtractorDependencies }

// NewExtractor validates the ports and models required for extraction.
func NewExtractor(deps ExtractorDependencies) (*Extractor, error) {
	if deps.Tx == nil || deps.Inspector == nil || deps.XML == nil || deps.Consent == nil ||
		deps.Idempotency == nil || deps.Limiter == nil || deps.Quota == nil || deps.Reader == nil ||
		deps.Catalog == nil || deps.RFCs == nil || deps.Clock == nil || deps.Logger == nil ||
		strings.TrimSpace(deps.ExtractModel) == "" || strings.TrimSpace(deps.EscalationModel) == "" {
		return nil, ErrMissingExtractionDependency
	}
	return &Extractor{deps: deps}, nil
}

// Extract processes one document. Documents stay in memory and are never logged.
func (e *Extractor) Extract(ctx context.Context, request ExtractRequest) (Extraction, error) {
	kind, err := e.inspect(ctx, request.Bytes)
	if err != nil {
		return Extraction{}, err
	}
	if kind == domain.DocumentXML {
		return e.extractXML(ctx, request)
	}
	return e.extractAI(ctx, request, kind)
}

func (e *Extractor) inspect(ctx context.Context, data []byte) (domain.DocumentKind, error) {
	kind, err := e.deps.Inspector.Sniff(ctx, data)
	if err != nil {
		return "", mapDocumentError(err)
	}
	if err := e.deps.Inspector.Check(ctx, kind, data); err != nil {
		return "", mapDocumentError(err)
	}
	return kind, nil
}

func (e *Extractor) extractXML(ctx context.Context, request ExtractRequest) (Extraction, error) {
	raw, err := e.deps.XML.Parse(request.Bytes)
	if err != nil {
		return Extraction{}, mapDocumentError(err)
	}
	return e.validatedResult(ctx, request, raw, nil, "xml")
}

func (e *Extractor) extractAI(ctx context.Context, request ExtractRequest, kind domain.DocumentKind) (Extraction, error) {
	if err := e.requireConsent(ctx, request.UserID); err != nil {
		return Extraction{}, err
	}
	release, err := e.deps.Limiter.Acquire(request.UserID)
	if err != nil {
		return Extraction{}, err
	}
	defer release()
	if err := e.claimIdempotency(ctx, request); err != nil {
		return Extraction{}, err
	}
	completed := false
	defer func() {
		if !completed {
			e.releaseIdempotency(ctx, request)
		}
	}()
	var document domain.Document
	var catalog []string
	var raw domain.RawDraft
	_, err = e.deps.Quota.Run(ctx, request.UserID, domain.KindScan, request.RequestID, func(callCtx context.Context) (ProviderResult, error) {
		prepared, prepareErr := e.prepare(callCtx, kind, request.Bytes)
		if prepareErr != nil {
			return ProviderResult{SkipRecord: true}, prepareErr
		}
		document = prepared
		var catalogErr error
		catalog, catalogErr = e.deps.Catalog.Codes(callCtx, request.UserID)
		if catalogErr != nil {
			return ProviderResult{SkipRecord: true}, fmt.Errorf("aiassist: read category catalog: %w", catalogErr)
		}
		result, callErr := e.readAndValidate(callCtx, document, catalog, request.RequestID)
		raw = result.raw
		return result.metering, callErr
	})
	if err != nil {
		return Extraction{}, err
	}
	// The provider returned a usable draft and its billed usage has been recorded.
	// Keep the idempotency claim if a later RFC or quota-state read fails.
	completed = true
	resultCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), postCallReadTimeout)
	defer cancel()
	result, err := e.validatedResult(resultCtx, request, raw, catalog, "ai")
	if err != nil {
		return Extraction{}, err
	}
	return result, nil
}

func (e *Extractor) requireConsent(ctx context.Context, userID string) error {
	var accepted bool
	err := e.deps.Tx.ReadOnly(ctx, userID, func(readCtx context.Context) error {
		_, isAccepted, err := e.deps.Consent.ConsentState(readCtx, userID)
		accepted = isAccepted
		return err
	})
	if err != nil {
		return fmt.Errorf("aiassist: read extraction consent: %w", err)
	}
	if !accepted {
		return apperr.Wrap(ErrConsentRequired, apperr.CodeConsentRequired, "Accept the current AI privacy notice before scanning.")
	}
	return nil
}

func (e *Extractor) claimIdempotency(ctx context.Context, request ExtractRequest) error {
	hash := idempotencyHash(request.IdempotencyKey)
	claimed := false
	err := e.deps.Tx.ReadWrite(ctx, request.UserID, func(writeCtx context.Context) error {
		var err error
		claimed, err = e.deps.Idempotency.Claim(writeCtx, request.UserID, string(domain.KindScan), hash, e.deps.Clock.Now())
		return err
	})
	if err != nil {
		return fmt.Errorf("aiassist: claim extraction idempotency: %w", err)
	}
	if !claimed {
		return apperr.Wrap(ErrIdempotencyConflict, apperr.CodeIdempotencyConflict, "This scan request was already used.")
	}
	return nil
}

func (e *Extractor) releaseIdempotency(ctx context.Context, request ExtractRequest) {
	releaseCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), idempotencyReleaseTimeout)
	defer cancel()
	err := e.deps.Tx.ReadWrite(releaseCtx, request.UserID, func(writeCtx context.Context) error {
		return e.deps.Idempotency.Release(writeCtx, request.UserID, string(domain.KindScan), idempotencyHash(request.IdempotencyKey))
	})
	if err != nil {
		e.deps.Logger.WarnContext(releaseCtx, "AI extraction idempotency release failed", slog.Any("error", err))
	}
}

func idempotencyHash(key string) [32]byte { return sha256.Sum256([]byte(key)) }

func (e *Extractor) prepare(ctx context.Context, kind domain.DocumentKind, data []byte) (domain.Document, error) {
	document, err := e.deps.Inspector.Prepare(ctx, kind, data)
	if err != nil {
		return domain.Document{}, mapDocumentError(err)
	}
	return document, nil
}

type extractionCallResult struct {
	raw      domain.RawDraft
	metering ProviderResult
}

// readAndValidate records an escalated first call as not_readable. If the final
// draft remains invalid, it is still returned to the user at low confidence and
// metered as not_readable; it consumes the billed daily cap but not success quota.
func (e *Extractor) readAndValidate(ctx context.Context, document domain.Document, catalog []string, requestID string) (extractionCallResult, error) {
	first, usage, err := e.deps.Reader.Read(ctx, document, e.deps.ExtractModel, catalog)
	firstCall := e.callRecord(usage, domain.OutcomeOK)
	if err != nil {
		firstCall.Outcome = providerOutcome(err)
		return extractionCallResult{metering: ProviderResult{Calls: []CallRecord{firstCall}}}, mapProviderError(err, e.deps.Logger, requestID)
	}
	_, _, failures := domain.ValidateDraft(first, catalog, today(e.deps.Clock.Now()))
	if failures == 0 {
		return extractionCallResult{raw: first, metering: ProviderResult{Usage: usage, Calls: []CallRecord{firstCall}}}, nil
	}
	firstCall.Outcome = domain.OutcomeNotReadable
	if deadline, ok := ctx.Deadline(); ok && time.Until(deadline) < e.deps.ProviderTimeout {
		return extractionCallResult{raw: first, metering: ProviderResult{Usage: usage, Calls: []CallRecord{firstCall}}}, nil
	}
	second, secondUsage, secondErr := e.deps.Reader.Read(ctx, document, e.deps.EscalationModel, catalog)
	secondCall := e.callRecord(secondUsage, domain.OutcomeOK)
	if secondErr != nil {
		secondCall.Outcome = providerOutcome(secondErr)
		return extractionCallResult{metering: ProviderResult{Calls: []CallRecord{firstCall, secondCall}}}, mapProviderError(secondErr, e.deps.Logger, requestID)
	}
	_, _, remainingFailures := domain.ValidateDraft(second, catalog, today(e.deps.Clock.Now()))
	if remainingFailures > 0 {
		secondCall.Outcome = domain.OutcomeNotReadable
	}
	return extractionCallResult{raw: second, metering: ProviderResult{Usage: secondUsage, Calls: []CallRecord{firstCall, secondCall}}}, nil
}

func (e *Extractor) callRecord(usage domain.Usage, outcome domain.Outcome) CallRecord {
	return CallRecord{Usage: usage, Outcome: outcome, CostMicroUSD: domain.CostMicroUSD(usage, e.deps.Prices)}
}

func (e *Extractor) validatedResult(ctx context.Context, request ExtractRequest, raw domain.RawDraft, catalog []string, source string) (Extraction, error) {
	draft, warnings, failures := domain.ValidateDraft(raw, catalog, today(e.deps.Clock.Now()))
	if failures > 0 && source == "ai" {
		draft = lowerFailingConfidence(draft, warnings)
	}
	direction, directionWarning, err := e.direction(ctx, request.UserID, draft)
	if err != nil {
		return Extraction{}, err
	}
	if directionWarning != nil {
		warnings = appendBoundedWarning(warnings, *directionWarning)
	}
	quota, err := e.deps.Quota.State(ctx, request.UserID)
	if err != nil {
		return Extraction{}, err
	}
	return Extraction{Source: source, Direction: direction, Draft: draft, Warnings: warnings, Quota: quota}, nil
}

func (e *Extractor) direction(ctx context.Context, userID string, draft domain.Draft) (string, *domain.Warning, error) {
	if draft.ReceiverRFC.Value != nil {
		owned, err := e.deps.RFCs.Owns(ctx, userID, *draft.ReceiverRFC.Value)
		if err != nil {
			return "", nil, fmt.Errorf("aiassist: check receiver RFC ownership: %w", err)
		}
		if owned {
			return "expense", nil, nil
		}
	}
	if draft.IssuerRFC.Value != nil {
		owned, err := e.deps.RFCs.Owns(ctx, userID, *draft.IssuerRFC.Value)
		if err != nil {
			return "", nil, fmt.Errorf("aiassist: check issuer RFC ownership: %w", err)
		}
		if owned {
			return "income", nil, nil
		}
	}
	warning := domain.Warning{Code: "not_my_rfc", Message: "Esta factura no corresponde a uno de tus RFC."}
	return "unknown", &warning, nil
}

func today(now time.Time) fiscalDate {
	parsed, err := fiscal.ParseDate(now.In(clock.Location()).Format("2006-01-02"))
	if err != nil {
		panic(fmt.Errorf("aiassist: formatted current date is invalid: %w", err))
	}
	return parsed
}

func appendBoundedWarning(warnings []domain.Warning, warning domain.Warning) []domain.Warning {
	if len(warnings) >= 20 {
		return warnings
	}
	for _, existing := range warnings {
		if existing.Code == warning.Code && existing.Field == warning.Field {
			return warnings
		}
	}
	return append(warnings, warning)
}

type fiscalDate = fiscal.Date

func lowerFailingConfidence(draft domain.Draft, warnings []domain.Warning) domain.Draft {
	for _, warning := range warnings {
		if warning.Code == "rfc_check_digit_mismatch" || warning.Code == "not_my_rfc" {
			continue
		}
		confidence := fieldConfidence(&draft, warning.Field)
		if confidence != nil && *confidence > 0.3 {
			*confidence = 0.3
		}
	}
	return draft
}

func fieldConfidence(draft *domain.Draft, field string) *float64 {
	switch field {
	case "issued_on":
		return &draft.IssuedOn.Confidence
	case "issuer_rfc":
		return &draft.IssuerRFC.Confidence
	case "issuer_name":
		return &draft.IssuerName.Confidence
	case "receiver_rfc":
		return &draft.ReceiverRFC.Confidence
	case "receiver_name":
		return &draft.ReceiverName.Confidence
	case "cfdi_uuid":
		return &draft.CFDIUUID.Confidence
	case "payment_method":
		return &draft.PaymentMethod.Confidence
	case "subtotal_cents":
		return &draft.SubtotalCents.Confidence
	case "iva_cents":
		return &draft.IVACents.Confidence
	case "isr_withheld_cents":
		return &draft.ISRWithheldCents.Confidence
	case "iva_withheld_cents":
		return &draft.IVAWithheldCents.Confidence
	case "total_cents":
		return &draft.TotalCents.Confidence
	default:
		return nil
	}
}

func providerOutcome(err error) domain.Outcome {
	switch {
	case errors.Is(err, domain.ErrNotReadable):
		return domain.OutcomeNotReadable
	case errors.Is(err, domain.ErrRefused):
		return domain.OutcomeRefused
	default:
		return domain.OutcomeError
	}
}

func mapProviderError(err error, logger *slog.Logger, requestID string) error {
	switch {
	case errors.Is(err, domain.ErrNotReadable), errors.Is(err, domain.ErrRefused):
		return apperr.Wrap(domain.ErrNotReadable, apperr.CodeNotReadable, "We could not read this document. Fill in the form manually.")
	case errors.Is(err, domain.ErrProviderMisconfigured):
		logger.Error("AI provider credentials are unavailable", slog.String("request_id", requestID))
		return apperr.Wrap(domain.ErrUnavailable, apperr.CodeUpstreamUnavailable, "AI service is temporarily unavailable.")
	default:
		return apperr.Wrap(domain.ErrUnavailable, apperr.CodeUpstreamUnavailable, "AI service is temporarily unavailable.")
	}
}

func mapDocumentError(err error) error {
	switch {
	case errors.Is(err, domain.ErrUnsupportedFile):
		return apperr.Wrap(domain.ErrUnsupportedFile, apperr.CodeUnsupportedFile, "This file type is not supported.")
	case errors.Is(err, domain.ErrPayloadTooLarge):
		return apperr.Wrap(domain.ErrPayloadTooLarge, apperr.CodePayloadTooLarge, "This document exceeds the upload limit.")
	default:
		return err
	}
}

// InFlightLimiter bounds local per-user AI calls. Across N instances the bound is N×max.
type InFlightLimiter struct {
	mu    sync.Mutex
	max   int
	users map[string]chan struct{}
}

// NewInFlightLimiter creates an in-process limiter; max must be positive.
func NewInFlightLimiter(max int) *InFlightLimiter {
	if max < 1 {
		max = 1
	}
	return &InFlightLimiter{max: max, users: make(map[string]chan struct{})}
}

// Acquire reserves a user's call slot and returns an idempotent release closure.
func (l *InFlightLimiter) Acquire(userID string) (func(), error) {
	l.mu.Lock()
	semaphore := l.users[userID]
	if semaphore == nil {
		semaphore = make(chan struct{}, l.max)
		l.users[userID] = semaphore
	}
	select {
	case semaphore <- struct{}{}:
		l.mu.Unlock()
		var once sync.Once
		return func() {
			once.Do(func() {
				<-semaphore
				l.mu.Lock()
				if len(semaphore) == 0 && l.users[userID] == semaphore {
					delete(l.users, userID)
				}
				l.mu.Unlock()
			})
		}, nil
	default:
		l.mu.Unlock()
		return nil, rateLimitError(time.Second, "Too many AI requests are in progress.")
	}
}
