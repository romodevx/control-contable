package usecase

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"
	"unicode/utf8"

	aiDomain "github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	"github.com/romodevx/control-contable/backend/internal/platform/usertext"
)

// ActivitySuggestionPromptVersion identifies the activity-suggestion prompt contract.
const ActivitySuggestionPromptVersion = "activity-suggestion-v1"

const maxActivitySuggestionCandidates = 30

// ErrInvalidActivitySuggestion marks an AI response with no usable catalog-backed result.
var ErrInvalidActivitySuggestion = errors.New("aiassist: invalid activity suggestion")

// ErrInvalidActivitySuggestionInput marks invalid client-provided description text.
var ErrInvalidActivitySuggestionInput = errors.New("aiassist: invalid activity suggestion input")

// ErrNoActivityMatch means catalog or model validation produced no usable activity.
var ErrNoActivityMatch = errors.New("aiassist: no matching activity")

// ActivitySuggestionRequest contains the transient, non-persisted description and request key.
type ActivitySuggestionRequest struct {
	UserID, IdempotencyKey, Description, RequestID string
}

// ActivitySuggestion is one sanitized, catalog-backed suggestion for user confirmation.
type ActivitySuggestion struct {
	Code           string  `json:"code"`
	SATDescription string  `json:"sat_description"`
	Label          string  `json:"label"`
	Confidence     float64 `json:"confidence"`
}

// ActivitySuggestionResult is a transient response returned to the caller.
type ActivitySuggestionResult struct {
	Suggestions []ActivitySuggestion `json:"suggestions"`
}

// ActivityClassifier returns structured suggestions restricted to request-scoped catalog codes.
type ActivityClassifier interface {
	SuggestActivities(context.Context, string, []string, string) ([]ActivityClassification, aiDomain.Usage, error)
}

// ActivityCandidate is a candidate copied from the active SAT catalog.
type ActivityCandidate struct {
	Code, Description string
}

// ActivitySearch returns a bounded set of active catalog candidates.
type ActivitySearch interface {
	TopN(context.Context, string, int) ([]ActivityCandidate, error)
}

// ActivityLabelSanitizer reuses the taxpayer activity value object's label rules.
type ActivityLabelSanitizer interface {
	SanitizeLabel(string) (string, error)
}

// ActivityClassification is untrusted structured output from the model.
type ActivityClassification struct {
	Code       string  `json:"code"`
	Label      string  `json:"label"`
	Confidence float64 `json:"confidence"`
}

// ActivitySuggestionDependencies wires the suggestion use case to AI and catalog adapters.
type ActivitySuggestionDependencies struct {
	Tx          tx.Manager
	Consent     ConsentReader
	Idempotency IdempotencyStore
	Limiter     *InFlightLimiter
	Quota       *QuotaService
	Search      ActivitySearch
	Sanitizer   ActivityLabelSanitizer
	Classifier  ActivityClassifier
	Model       string
	Prices      aiDomain.PriceTable
	Clock       clock.Clock
	Logger      *slog.Logger
	// Timeout bounds the provider call; zero leaves only the request deadline
	// (the client and the request context still bound it).
	Timeout time.Duration
}

// ActivitySuggester finds matching catalog candidates and asks Haiku to rank them.
type ActivitySuggester struct {
	deps ActivitySuggestionDependencies
}

// NewActivitySuggester validates and wires the activity suggestion use case.
func NewActivitySuggester(deps ActivitySuggestionDependencies) (*ActivitySuggester, error) {
	if deps.Tx == nil || deps.Consent == nil || deps.Idempotency == nil || deps.Limiter == nil || deps.Quota == nil || deps.Search == nil || deps.Sanitizer == nil || deps.Classifier == nil || strings.TrimSpace(deps.Model) == "" || deps.Clock == nil || deps.Logger == nil || deps.Timeout < 0 {
		return nil, errors.New("aiassist: missing activity suggestion dependency")
	}
	return &ActivitySuggester{deps: deps}, nil
}

// Suggest returns active catalog suggestions without storing or logging the description.
func (s *ActivitySuggester) Suggest(ctx context.Context, request ActivitySuggestionRequest) (ActivitySuggestionResult, error) {
	description := strings.TrimSpace(request.Description)
	if !utf8.ValidString(description) || utf8.RuneCountInString(description) < 3 || utf8.RuneCountInString(description) > 300 || usertext.HasInvisible(description) {
		const message = "La descripción debe tener entre 3 y 300 caracteres y no incluir caracteres invisibles."
		return ActivitySuggestionResult{}, apperr.Wrap(ErrInvalidActivitySuggestionInput, apperr.CodeValidationFailed, message).WithFields(apperr.FieldError{
			Field: "description", Code: "invalid_description", Message: message,
		})
	}
	if request.UserID == "" || request.IdempotencyKey == "" {
		return ActivitySuggestionResult{}, ErrInvalidActivitySuggestion
	}
	if err := s.requireConsent(ctx, request.UserID); err != nil {
		return ActivitySuggestionResult{}, err
	}
	release, err := s.deps.Limiter.Acquire(request.UserID)
	if err != nil {
		return ActivitySuggestionResult{}, err
	}
	defer release()
	if err := s.claim(ctx, request); err != nil {
		return ActivitySuggestionResult{}, err
	}
	answered := false
	defer func() {
		if !answered {
			s.releaseClaim(ctx, request)
		}
	}()
	var candidates []ActivityCandidate
	err = s.deps.Tx.ReadOnly(ctx, request.UserID, func(readCtx context.Context) error {
		var searchErr error
		candidates, searchErr = s.deps.Search.TopN(readCtx, description, maxActivitySuggestionCandidates)
		return searchErr
	})
	if err != nil {
		return ActivitySuggestionResult{}, fmt.Errorf("aiassist: search activity candidates: %w", err)
	}
	if len(candidates) == 0 {
		return ActivitySuggestionResult{}, noActivityMatchError()
	}
	if len(candidates) > maxActivitySuggestionCandidates {
		candidates = candidates[:maxActivitySuggestionCandidates]
	}
	codes := make([]string, 0, len(candidates))
	byCode := make(map[string]ActivityCandidate, len(candidates))
	for _, candidate := range candidates {
		if _, exists := byCode[candidate.Code]; exists {
			continue
		}
		byCode[candidate.Code] = candidate
		codes = append(codes, candidate.Code)
	}
	var result ActivitySuggestionResult
	_, err = s.deps.Quota.Run(ctx, request.UserID, aiDomain.KindActivity, request.RequestID, func(callCtx context.Context) (ProviderResult, error) {
		if s.deps.Timeout > 0 {
			var cancel context.CancelFunc
			callCtx, cancel = context.WithTimeout(callCtx, s.deps.Timeout)
			defer cancel()
		}
		classifications, usage, callErr := s.deps.Classifier.SuggestActivities(callCtx, description, codes, s.deps.Model)
		call := CallRecord{Usage: usage, PromptVersion: ActivitySuggestionPromptVersion, Outcome: aiDomain.OutcomeOK, CostMicroUSD: aiDomain.CostMicroUSD(usage, s.deps.Prices)}
		if callErr != nil {
			call.Outcome = providerOutcome(callErr)
			return ProviderResult{Outcome: call.Outcome, Calls: []CallRecord{call}}, mapAdviceProviderError(callErr, s.deps.Logger, request.RequestID)
		}
		result.Suggestions = sanitizeActivitySuggestions(classifications, byCode, s.deps.Sanitizer)
		if len(result.Suggestions) == 0 {
			call.Outcome = aiDomain.OutcomeNotReadable
		}
		return ProviderResult{Outcome: call.Outcome, Usage: usage, Calls: []CallRecord{call}}, nil
	})
	if err != nil {
		return ActivitySuggestionResult{}, err
	}
	if len(result.Suggestions) == 0 {
		return ActivitySuggestionResult{}, noActivityMatchError()
	}
	answered = true
	s.deps.Logger.InfoContext(ctx, "AI activity suggestions completed", slog.String("event", "ai_activity_suggestions_completed"), slog.String("user_id", request.UserID), slog.Int("candidate_count", len(candidates)), slog.Int("suggestion_count", len(result.Suggestions)), slog.String("prompt_version", ActivitySuggestionPromptVersion), slog.String("request_id", request.RequestID))
	return result, nil
}

func noActivityMatchError() error {
	return apperr.Wrap(ErrNoActivityMatch, apperr.CodeValidationFailed, "Describe la actividad de otra manera para encontrar coincidencias.").WithFields(apperr.FieldError{
		Field: "description", Code: "no_match", Message: "Describe la actividad de otra manera para encontrar coincidencias.",
	})
}

func sanitizeActivitySuggestions(classifications []ActivityClassification, candidates map[string]ActivityCandidate, sanitizer ActivityLabelSanitizer) []ActivitySuggestion {
	result := make([]ActivitySuggestion, 0, min(len(classifications), 3))
	seen := make(map[string]struct{}, 3)
	for _, classification := range classifications {
		if len(result) == 3 {
			break
		}
		candidate, ok := candidates[classification.Code]
		if !ok {
			continue
		}
		if _, duplicate := seen[classification.Code]; duplicate {
			continue
		}
		label, err := sanitizer.SanitizeLabel(classification.Label)
		if err != nil {
			continue
		}
		seen[classification.Code] = struct{}{}
		result = append(result, ActivitySuggestion{
			Code: classification.Code, SATDescription: candidate.Description,
			Label: label, Confidence: clampConfidence(classification.Confidence),
		})
	}
	return result
}

func (s *ActivitySuggester) requireConsent(ctx context.Context, userID string) error {
	var accepted bool
	if err := s.deps.Tx.ReadOnly(ctx, userID, func(readCtx context.Context) error {
		_, isAccepted, err := s.deps.Consent.ConsentState(readCtx, userID)
		accepted = isAccepted
		return err
	}); err != nil {
		return fmt.Errorf("aiassist: read activity suggestion consent: %w", err)
	}
	if !accepted {
		return apperr.Wrap(ErrConsentRequired, apperr.CodeConsentRequired, "Accept the current AI notice before processing.")
	}
	return nil
}

func (s *ActivitySuggester) claim(ctx context.Context, request ActivitySuggestionRequest) error {
	claimed := false
	err := s.deps.Tx.ReadWrite(ctx, request.UserID, func(readCtx context.Context) error {
		var err error
		claimed, err = s.deps.Idempotency.Claim(readCtx, request.UserID, string(aiDomain.KindActivity), idempotencyHash(request.IdempotencyKey), s.deps.Clock.Now())
		return err
	})
	if err != nil {
		return fmt.Errorf("aiassist: claim activity suggestion idempotency: %w", err)
	}
	if !claimed {
		return apperr.Wrap(ErrIdempotencyConflict, apperr.CodeIdempotencyConflict, "This key was already used. Send a new key to try again.")
	}
	return nil
}

func (s *ActivitySuggester) releaseClaim(ctx context.Context, request ActivitySuggestionRequest) {
	releaseCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), idempotencyReleaseTimeout)
	defer cancel()
	err := s.deps.Tx.ReadWrite(releaseCtx, request.UserID, func(readCtx context.Context) error {
		return s.deps.Idempotency.Release(readCtx, request.UserID, string(aiDomain.KindActivity), idempotencyHash(request.IdempotencyKey))
	})
	if err != nil {
		s.deps.Logger.ErrorContext(releaseCtx, "AI activity suggestion idempotency release failed",
			slog.String("event", "ai_activity_suggestion_idempotency_release_failed"),
			slog.String("user_id", request.UserID), slog.String("request_id", request.RequestID),
			slog.String("error", "release failed"),
		)
	}
}
