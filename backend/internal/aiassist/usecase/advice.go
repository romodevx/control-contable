package usecase

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"strings"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	"github.com/romodevx/control-contable/backend/internal/platform/usertext"
)

// ErrMissingAdviceDependency identifies incomplete advisor wiring.
var ErrMissingAdviceDependency = errors.New("aiassist: missing advice dependency")

// ErrAdviceCategoryUnknown marks a category that disappeared from expense rules.
var ErrAdviceCategoryUnknown = errors.New("aiassist: advice category is unknown")

const maxAdviceDescriptionRunes = 200
const adviceLegend = "Esto es un aproximado. No todos los gastos aplican para tu giro comercial."

// AdviceRequest describes one rules-only or AI-assisted deductibility request.
type AdviceRequest struct {
	UserID, TaxpayerID, IdempotencyKey string
	Regime                             fiscal.RegimeCode
	CategoryCode                       *string
	Description                        string
	AmountCents                        int64
	PaymentMethod                      string
	HasCFDI                            bool
	PaidOn                             fiscal.Date
	RequestID                          string
}

// AdviceResult contains fixed-template advice and the user's current advice quota.
type AdviceResult struct {
	Advice                domain.Advice
	Source                string
	SuggestedCategoryCode *string
	Quota                 Quota
}

// AdvisorDependencies wires deductibility advice without importing expenses.
type AdvisorDependencies struct {
	Tx                 tx.Manager
	Rules              AdviceRules
	Consent            ConsentReader
	Idempotency        IdempotencyStore
	Limiter            *InFlightLimiter
	Quota              *QuotaService
	Classifier         CategoryClassifier
	GroundedClassifier GroundedClassifier
	GroundingFlag      GroundingFlag
	Activity           TaxpayerActivity
	RuleRefs           RuleLegalRefs
	Passages           PassageReader
	Model              string
	Prices             domain.PriceTable
	Clock              clock.Clock
	Logger             *slog.Logger
}

// Advisor coordinates rules-only and consented AI classification advice.
type Advisor struct{ deps AdvisorDependencies }

// NewAdvisor validates all required advice dependencies.
func NewAdvisor(deps AdvisorDependencies) (*Advisor, error) {
	if deps.Tx == nil || deps.Rules == nil || deps.Consent == nil || deps.Idempotency == nil || deps.Limiter == nil || deps.Quota == nil || deps.Classifier == nil || deps.Clock == nil || deps.Logger == nil || strings.TrimSpace(deps.Model) == "" {
		return nil, ErrMissingAdviceDependency
	}
	return &Advisor{deps: deps}, nil
}

// Advise evaluates the selected catalog category or classifies a description.
func (a *Advisor) Advise(ctx context.Context, request AdviceRequest) (AdviceResult, error) {
	normalized, err := normalizeAdviceDescription(request.Description)
	if err != nil {
		return AdviceResult{}, err
	}
	request.Description = normalized
	if request.AmountCents < 0 {
		return AdviceResult{}, adviceFieldError("amount_cents", "minimum", "Must be greater than or equal to zero.")
	}
	if request.IdempotencyKey == "" {
		return AdviceResult{}, adviceFieldError("Idempotency-Key", "required", "This header is required.")
	}
	if request.CategoryCode != nil {
		if a.groundingEnabled(ctx) {
			return a.groundedRulesOnly(ctx, request)
		}
		return a.rulesOnly(ctx, request)
	}
	if request.Description == "" {
		return AdviceResult{}, adviceFieldError("description", "required", "This field is required.")
	}
	codes, err := a.deps.Rules.Context(ctx, request.UserID, request.TaxpayerID, request.Regime, request.PaidOn)
	if err != nil {
		return AdviceResult{}, err
	}
	if len(codes) == 0 {
		// Nothing to classify into: never bill a call that can only fail.
		return a.uncertainResult(ctx, request.UserID)
	}
	if a.groundingEnabled(ctx) {
		return a.groundedAI(ctx, request, codes)
	}
	if err := a.requireConsent(ctx, request.UserID); err != nil {
		return AdviceResult{}, err
	}
	release, err := a.deps.Limiter.Acquire(request.UserID)
	if err != nil {
		return AdviceResult{}, err
	}
	defer release()
	if err := a.claim(ctx, request); err != nil {
		return AdviceResult{}, err
	}
	// The claim survives only an answered request (ok or not_readable), as
	// in extraction; a failed call is metered but can be retried.
	answered := false
	defer func() {
		if !answered {
			a.releaseClaim(ctx, request)
		}
	}()
	var classification Classification
	_, err = a.deps.Quota.Run(ctx, request.UserID, domain.KindAdvice, request.RequestID, func(callCtx context.Context) (ProviderResult, error) {
		result, usage, callErr := a.deps.Classifier.Classify(callCtx, request.Description, codes, a.deps.Model)
		call := CallRecord{Usage: usage, Outcome: domain.OutcomeOK, CostMicroUSD: domain.CostMicroUSD(usage, a.deps.Prices)}
		if errors.Is(callErr, domain.ErrNotReadable) || (callErr == nil && !containsCode(codes, result.CategoryCode)) {
			call.Outcome = domain.OutcomeNotReadable
			return ProviderResult{Outcome: domain.OutcomeNotReadable, Calls: []CallRecord{call}}, nil
		}
		if callErr != nil {
			call.Outcome = providerOutcome(callErr)
			return ProviderResult{Outcome: call.Outcome, Calls: []CallRecord{call}}, mapAdviceProviderError(callErr, a.deps.Logger, request.RequestID)
		}
		classification = result
		classification.Confidence = clampConfidence(classification.Confidence)
		return ProviderResult{Outcome: domain.OutcomeOK, Usage: usage, Calls: []CallRecord{call}}, nil
	})
	if err != nil {
		return AdviceResult{}, err
	}
	answered = true
	resultCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), postCallReadTimeout)
	defer cancel()
	if classification.CategoryCode == "" || !containsCode(codes, classification.CategoryCode) {
		return a.uncertainResult(resultCtx, request.UserID)
	}
	facts, err := a.deps.Rules.Facts(resultCtx, adviceFactsInput(request, classification.CategoryCode))
	if err != nil {
		if errors.Is(err, ErrAdviceCategoryUnknown) {
			return a.uncertainResult(resultCtx, request.UserID)
		}
		return AdviceResult{}, err
	}
	facts.Classified = &domain.Classification{Confidence: classification.Confidence}
	quota, err := a.adviceQuota(resultCtx, request.UserID)
	if err != nil {
		return AdviceResult{}, err
	}
	advice := domain.Advise(facts)
	result := AdviceResult{Advice: advice, Source: "rules_ai", Quota: quota}
	if advice.Verdict != domain.VerdictUncertain {
		category := classification.CategoryCode
		result.SuggestedCategoryCode = &category
	}
	return result, nil
}

func (a *Advisor) uncertainResult(ctx context.Context, userID string) (AdviceResult, error) {
	quota, err := a.adviceQuota(ctx, userID)
	if err != nil {
		return AdviceResult{}, err
	}
	return AdviceResult{Advice: uncertainAdvice(), Source: "rules_ai", Quota: quota}, nil
}

func (a *Advisor) rulesOnly(ctx context.Context, request AdviceRequest) (AdviceResult, error) {
	facts, err := a.deps.Rules.Facts(ctx, adviceFactsInput(request, *request.CategoryCode))
	if err != nil {
		return AdviceResult{}, err
	}
	quota, err := a.adviceQuota(ctx, request.UserID)
	if err != nil {
		return AdviceResult{}, err
	}
	category := *request.CategoryCode
	return AdviceResult{Advice: domain.Advise(facts), Source: "rules", SuggestedCategoryCode: &category, Quota: quota}, nil
}

func (a *Advisor) adviceQuota(ctx context.Context, userID string) (Quota, error) {
	state, err := a.deps.Quota.AdviceState(ctx, userID)
	if err != nil {
		return Quota{}, err
	}
	return Quota{Advice: state}, nil
}

func adviceFactsInput(request AdviceRequest, category string) AdviceFactsInput {
	return AdviceFactsInput{UserID: request.UserID, TaxpayerID: request.TaxpayerID, Regime: request.Regime, CategoryCode: category, AmountCents: request.AmountCents, PaymentMethod: request.PaymentMethod, HasCFDI: request.HasCFDI, PaidOn: request.PaidOn}
}

func (a *Advisor) requireConsent(ctx context.Context, userID string) error {
	var accepted bool
	err := a.deps.Tx.ReadOnly(ctx, userID, func(readCtx context.Context) error {
		_, isAccepted, err := a.deps.Consent.ConsentState(readCtx, userID)
		accepted = isAccepted
		return err
	})
	if err != nil {
		return fmt.Errorf("aiassist: read advice consent: %w", err)
	}
	if !accepted {
		return apperr.Wrap(ErrConsentRequired, apperr.CodeConsentRequired, "Accept the current AI privacy notice before requesting advice.")
	}
	return nil
}

func (a *Advisor) claim(ctx context.Context, request AdviceRequest) error {
	claimed := false
	err := a.deps.Tx.ReadWrite(ctx, request.UserID, func(writeCtx context.Context) error {
		var err error
		claimed, err = a.deps.Idempotency.Claim(writeCtx, request.UserID, string(domain.KindAdvice), idempotencyHash(request.IdempotencyKey), a.deps.Clock.Now())
		return err
	})
	if err != nil {
		return fmt.Errorf("aiassist: claim advice idempotency: %w", err)
	}
	if !claimed {
		return apperr.Wrap(ErrIdempotencyConflict, apperr.CodeIdempotencyConflict, "This advice request was already used. Send a new key to ask again.")
	}
	return nil
}

func (a *Advisor) releaseClaim(ctx context.Context, request AdviceRequest) {
	releaseCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), idempotencyReleaseTimeout)
	defer cancel()
	err := a.deps.Tx.ReadWrite(releaseCtx, request.UserID, func(writeCtx context.Context) error {
		return a.deps.Idempotency.Release(writeCtx, request.UserID, string(domain.KindAdvice), idempotencyHash(request.IdempotencyKey))
	})
	if err != nil {
		a.deps.Logger.WarnContext(releaseCtx, "AI advice idempotency release failed", slog.Any("error", err))
	}
}

func normalizeAdviceDescription(raw string) (string, error) {
	text := norm.NFC.String(strings.TrimSpace(raw))
	if utf8.RuneCountInString(text) > maxAdviceDescriptionRunes {
		return "", adviceFieldError("description", "too_long", "Use 200 characters or fewer.")
	}
	if usertext.HasInvisible(text) {
		return "", adviceFieldError("description", usertext.DetailInvisibleCharacters, "Remove invisible or formatting characters.")
	}
	return text, nil
}

func adviceFieldError(field, code, message string) error {
	return apperr.New(apperr.CodeValidationFailed, "One or more fields are invalid.").WithFields(apperr.FieldError{Field: field, Code: code, Message: message})
}

func containsCode(codes []string, candidate string) bool {
	if candidate == "" {
		return false
	}
	for _, code := range codes {
		if code == candidate {
			return true
		}
	}
	return false
}

func clampConfidence(value float64) float64 {
	if math.IsNaN(value) || value < 0 {
		return 0
	}
	if value > 1 {
		return 1
	}
	return value
}

func uncertainAdvice() domain.Advice {
	return domain.Advice{Verdict: domain.VerdictUncertain, Reasons: []string{"No pude identificar la categoría de este gasto. Elige la categoría en el formulario."}, LegalBasis: "", Conditions: []string{}, Legend: adviceLegend}
}

func mapAdviceProviderError(err error, logger *slog.Logger, requestID string) error {
	if errors.Is(err, domain.ErrProviderMisconfigured) {
		logger.Error("AI provider credentials are unavailable", slog.String("request_id", requestID))
	}
	return apperr.Wrap(domain.ErrUnavailable, apperr.CodeUpstreamUnavailable, "AI service is temporarily unavailable.")
}
