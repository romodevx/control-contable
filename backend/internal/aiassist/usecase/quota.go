package usecase

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"sync"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

var (
	// ErrQuotaExhausted identifies a request refused before provider access.
	ErrQuotaExhausted = errors.New("aiassist: quota exhausted")
	// ErrMissingQuotaDependency identifies invalid service wiring.
	ErrMissingQuotaDependency = errors.New("aiassist: missing quota dependency")
	// ErrGlobalCostCapReached identifies a global daily spend refusal.
	ErrGlobalCostCapReached = errors.New("aiassist: global daily cost cap reached")
	// ErrCostReservationUnavailable identifies a billed call without a safe cost reservation.
	ErrCostReservationUnavailable = errors.New("aiassist: cost reservation unavailable")
)

const recordTimeout = 5 * time.Second

// AccessView is the existing access policy's client-safe entitlement view.
type AccessView interface {
	View(ctx context.Context, userID string) (access.View, error)
}

// Quota is the public view of both independent AI counters.
type Quota struct {
	Scans           domain.State
	Advice          domain.State
	AccessLevel     access.Level
	ResetsAt        *time.Time
	UpgradeRequired bool
	ConsentVersion  string
	ConsentAccepted bool
}

// QuotaService owns quota reads and metering around provider calls.
type QuotaService struct {
	txm                 tx.Manager
	ledger              QuotaLedger
	access              AccessView
	policy              domain.QuotaPolicy
	clock               clock.Clock
	logger              *slog.Logger
	consent             ConsentReader
	globalCapLogMu      sync.Mutex
	lastGlobalCapLogDay string
}

// ErrRateLimited carries the retry delay for a denied AI request.
type ErrRateLimited struct{ RetryAfter time.Duration }

func (*ErrRateLimited) Error() string { return "aiassist: rate limited" }

// QuotaExhaustedError carries the reset instant for windowed quotas. A nil
// reset denotes a lifetime or non-renewing quota.
type QuotaExhaustedError struct{ ResetsAt *time.Time }

func (*QuotaExhaustedError) Error() string { return ErrQuotaExhausted.Error() }

func (*QuotaExhaustedError) Unwrap() error { return ErrQuotaExhausted }

// NewQuotaService validates and wires quota dependencies.
func NewQuotaService(txm tx.Manager, ledger QuotaLedger, accessView AccessView, consent ConsentReader, policy domain.QuotaPolicy, clk clock.Clock, logger *slog.Logger) (*QuotaService, error) {
	if txm == nil || ledger == nil || accessView == nil || consent == nil || clk == nil || policy.Location == nil || logger == nil {
		return nil, ErrMissingQuotaDependency
	}
	return &QuotaService{txm: txm, ledger: ledger, access: accessView, consent: consent, policy: policy, clock: clk, logger: logger}, nil
}

// State returns the user's scan and advice counters at one clock instant.
func (s *QuotaService) State(ctx context.Context, userID string) (Quota, error) {
	now := s.clock.Now()
	var out Quota
	err := s.txm.ReadOnly(ctx, userID, func(ctx context.Context) error {
		view, err := s.access.View(ctx, userID)
		if err != nil {
			return fmt.Errorf("aiassist: read access: %w", err)
		}
		level := domain.AccessLevel(view.Level)
		since, _ := s.policy.Window(level, now)
		scans, err := s.ledger.CountOK(ctx, userID, domain.KindScan, since)
		if err != nil {
			return fmt.Errorf("aiassist: count scans: %w", err)
		}
		advice, err := s.ledger.CountOK(ctx, userID, domain.KindAdvice, since)
		if err != nil {
			return fmt.Errorf("aiassist: count advice: %w", err)
		}
		scanState, adviceState, summaryReset, upgrade := s.policy.Summary(level, scans, advice, now)
		out = Quota{Scans: scanState, Advice: adviceState, AccessLevel: view.Level, ResetsAt: summaryReset, UpgradeRequired: upgrade}
		out.ConsentVersion, out.ConsentAccepted, err = s.consent.ConsentState(ctx, userID)
		if err != nil {
			return fmt.Errorf("aiassist: read consent: %w", err)
		}
		return nil
	})
	return out, err
}

// AdviceState returns only the advice counter for rules-only responses. It
// deliberately does not read consent because no provider access is involved.
func (s *QuotaService) AdviceState(ctx context.Context, userID string) (domain.State, error) {
	now := s.clock.Now()
	var state domain.State
	err := s.txm.ReadOnly(ctx, userID, func(readCtx context.Context) error {
		view, err := s.access.View(readCtx, userID)
		if err != nil {
			return fmt.Errorf("aiassist: read access: %w", err)
		}
		level := domain.AccessLevel(view.Level)
		since, _ := s.policy.Window(level, now)
		used, err := s.ledger.CountOK(readCtx, userID, domain.KindAdvice, since)
		if err != nil {
			return fmt.Errorf("aiassist: count advice: %w", err)
		}
		_, advice, _, _ := s.policy.Summary(level, 0, used, now)
		state = advice
		return nil
	})
	return state, err
}

// Run checks quota in a short locked transaction, runs the provider callback
// outside all database transactions, then stores metadata in a second short
// transaction. Calls already in flight may finish after another call consumes
// the last slot; those results are still recorded because the user received the
// value. An escalated first call is recorded as not_readable. A final still-invalid
// draft is returned to the user and recorded as not_readable, so it does not consume
// success quota; billed calls remain bounded by the per-user AI rate limit.
func (s *QuotaService) Run(ctx context.Context, userID string, kind domain.Kind, requestID string, run func(context.Context) (ProviderResult, error)) (domain.Usage, error) {
	if kind != domain.KindScan && kind != domain.KindAdvice && kind != domain.KindActivity {
		return domain.Usage{}, fmt.Errorf("aiassist: unknown quota kind %q", kind)
	}
	if run == nil {
		return domain.Usage{}, errors.New("aiassist: nil quota operation")
	}
	if err := s.check(ctx, userID, kind); err != nil {
		return domain.Usage{}, err
	}
	result, callErr := run(ctx)
	if !validOutcome(result.Outcome) {
		result.Outcome = domain.OutcomeError
	}
	if callErr != nil && result.Outcome == domain.OutcomeOK {
		result.Outcome = domain.OutcomeError
	}
	calls := result.Calls
	if len(calls) == 0 && !result.SkipRecord {
		calls = []CallRecord{{Usage: result.Usage, Outcome: result.Outcome, CostMicroUSD: result.CostMicroUSD}}
	}
	for _, call := range calls {
		if !validOutcome(call.Outcome) {
			call.Outcome = domain.OutcomeError
		}
		if callErr != nil && call.Outcome == domain.OutcomeOK && len(result.Calls) == 0 {
			call.Outcome = domain.OutcomeError
		}
		if err := s.record(ctx, userID, kind, requestID, call.PromptVersion, call.CorpusVersion, call.Usage, call.Outcome, call.CostMicroUSD); err != nil {
			s.logger.ErrorContext(context.WithoutCancel(ctx), "AI usage metering failed", slog.String("event", "ai_metering_failed"), slog.String("severity", "ERROR"), slog.String("kind", string(kind)), slog.String("outcome", string(call.Outcome)), slog.String("model", call.Usage.Model), slog.String("request_id", requestID), slog.Any("error", err))
		}
	}
	return result.Usage, callErr
}

func (s *QuotaService) check(ctx context.Context, userID string, kind domain.Kind) error {
	return s.txm.ReadWrite(ctx, userID, func(ctx context.Context) error {
		if err := s.ledger.LockUser(ctx, userID); err != nil {
			return fmt.Errorf("aiassist: lock quota: %w", err)
		}
		view, err := s.access.View(ctx, userID)
		if err != nil {
			return fmt.Errorf("aiassist: read access: %w", err)
		}
		level := domain.AccessLevel(view.Level)
		now := s.clock.Now()
		if kind != domain.KindActivity {
			since, resetsAt := s.policy.Window(level, now)
			used, err := s.ledger.CountOK(ctx, userID, kind, since)
			if err != nil {
				return fmt.Errorf("aiassist: count quota: %w", err)
			}
			if used >= s.policy.Limit(level, kind) {
				return apperr.Wrap(&QuotaExhaustedError{ResetsAt: resetsAt}, apperr.CodeQuotaExhausted, "AI quota exhausted.")
			}
		}
		dayStart, nextDay := dailyWindow(now, s.policy.Location)
		billed, err := s.ledger.CountBilledSince(ctx, userID, dayStart)
		if err != nil {
			return fmt.Errorf("aiassist: count billed calls: %w", err)
		}
		if billed >= s.policy.DailyCallLimit(level) {
			return rateLimitError(nextDay.Sub(now), "The AI daily request limit has been reached.")
		}
		reservation := s.policy.AdviceReservationMicroUSD
		if kind == domain.KindScan {
			reservation = s.policy.ScanReservationMicroUSD
		}
		if s.policy.UserDailyCostCapMicroUSD > 0 || s.policy.GlobalDailyCostCapMicroUSD > 0 {
			if reservation == 0 {
				return apperr.Wrap(ErrCostReservationUnavailable, apperr.CodeUpstreamUnavailable, "The AI provider is temporarily unavailable.")
			}
			userSpend, err := s.ledger.CostSince(ctx, userID, dayStart)
			if err != nil {
				return fmt.Errorf("aiassist: sum user AI cost: %w", err)
			}
			if userSpend > s.policy.UserDailyCostCapMicroUSD-reservation {
				return rateLimitError(nextDay.Sub(now), "The AI daily request limit has been reached.")
			}
			globalSpend, err := s.ledger.GlobalCostOn(ctx, dayStart)
			if err != nil {
				return fmt.Errorf("aiassist: sum global AI cost: %w", err)
			}
			if globalSpend > s.policy.GlobalDailyCostCapMicroUSD-reservation {
				// The per-user limiter bounds outstanding reservations per active user per
				// instance. Aggregate global overshoot scales with active users; there is no global lock.
				if s.shouldLogGlobalCapRefusal() {
					s.logger.ErrorContext(ctx, "AI global daily cost cap reached", slog.String("event", "ai_global_cost_cap_reached"), slog.String("severity", "ERROR"))
				}
				return apperr.Wrap(ErrGlobalCostCapReached, apperr.CodeUpstreamUnavailable, "The AI provider is temporarily unavailable.")
			}
		}
		return nil
	})
}

func (s *QuotaService) shouldLogGlobalCapRefusal() bool {
	day := s.clock.Now().In(s.policy.Location).Format("2006-01-02")
	s.globalCapLogMu.Lock()
	defer s.globalCapLogMu.Unlock()
	if s.lastGlobalCapLogDay == day {
		return false
	}
	s.lastGlobalCapLogDay = day
	return true
}

func dailyWindow(now time.Time, location *time.Location) (start, next time.Time) {
	localNow := now.In(location)
	start = time.Date(localNow.Year(), localNow.Month(), localNow.Day(), 0, 0, 0, 0, location)
	return start, start.AddDate(0, 0, 1)
}

func rateLimitError(retryAfter time.Duration, message string) error {
	return apperr.Wrap(&ErrRateLimited{RetryAfter: retryAfter}, apperr.CodeRateLimited, message)
}

func (s *QuotaService) record(ctx context.Context, userID string, kind domain.Kind, requestID, promptVersion, corpusVersion string, usage domain.Usage, outcome domain.Outcome, cost int64) error {
	recordCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), recordTimeout)
	defer cancel()
	return s.txm.ReadWrite(recordCtx, userID, func(ctx context.Context) error {
		return s.ledger.Insert(ctx, UsageRecord{UserID: userID, Kind: kind, PromptVersion: promptVersion, CorpusVersion: corpusVersion, Usage: usage, CostMicroUSD: cost, Outcome: outcome, RequestID: requestID})
	})
}

func validOutcome(outcome domain.Outcome) bool {
	switch outcome {
	case domain.OutcomeOK, domain.OutcomeNotReadable, domain.OutcomeRefused, domain.OutcomeError:
		return true
	default:
		return false
	}
}
