package usecase

import (
	"context"
	"errors"
	"fmt"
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
)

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
}

// QuotaService owns quota reads and metering around provider calls.
type QuotaService struct {
	txm    tx.Manager
	ledger QuotaLedger
	access AccessView
	policy domain.QuotaPolicy
	clock  clock.Clock
}

// NewQuotaService validates and wires quota dependencies.
func NewQuotaService(txm tx.Manager, ledger QuotaLedger, accessView AccessView, policy domain.QuotaPolicy, clk clock.Clock) (*QuotaService, error) {
	if txm == nil || ledger == nil || accessView == nil || clk == nil {
		return nil, ErrMissingQuotaDependency
	}
	return &QuotaService{txm: txm, ledger: ledger, access: accessView, policy: policy, clock: clk}, nil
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
		since, resetsAt := s.policy.Window(level, now)
		scans, err := s.ledger.CountOK(ctx, userID, domain.KindScan, since)
		if err != nil {
			return fmt.Errorf("aiassist: count scans: %w", err)
		}
		advice, err := s.ledger.CountOK(ctx, userID, domain.KindAdvice, since)
		if err != nil {
			return fmt.Errorf("aiassist: count advice: %w", err)
		}
		out = Quota{
			Scans:       s.policy.QuotaState(level, domain.KindScan, scans, now),
			Advice:      s.policy.QuotaState(level, domain.KindAdvice, advice, now),
			AccessLevel: view.Level, ResetsAt: resetsAt,
			UpgradeRequired: view.Level == access.LevelReadOnly || (view.Level == access.LevelTrial && (scans >= s.policy.Limit(level, domain.KindScan) || advice >= s.policy.Limit(level, domain.KindAdvice))),
		}
		return nil
	})
	return out, err
}

// Run checks quota in a short locked transaction, runs the provider callback
// outside all database transactions, then stores metadata in a second short
// locked transaction. The second lock serializes ledger writes. Calls already
// in flight may finish after another call consumes the last slot; those
// successful results are still recorded because the user received the value.
// The resulting overshoot is bounded by the per-minute in-flight request cap.
func (s *QuotaService) Run(ctx context.Context, userID string, kind domain.Kind, requestID string, run func(context.Context) (domain.Usage, domain.Outcome, int64, error)) (domain.Usage, error) {
	if kind != domain.KindScan && kind != domain.KindAdvice {
		return domain.Usage{}, fmt.Errorf("aiassist: unknown quota kind %q", kind)
	}
	if run == nil {
		return domain.Usage{}, errors.New("aiassist: nil quota operation")
	}
	if err := s.check(ctx, userID, kind); err != nil {
		return domain.Usage{}, err
	}
	usage, outcome, cost, callErr := run(ctx)
	if !validOutcome(outcome) {
		outcome = domain.OutcomeError
	}
	if callErr != nil && outcome == domain.OutcomeOK {
		outcome = domain.OutcomeError
	}
	if err := s.record(ctx, userID, kind, requestID, usage, outcome, cost); err != nil {
		return domain.Usage{}, errors.Join(callErr, fmt.Errorf("aiassist: record quota usage: %w", err))
	}
	return usage, callErr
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
		since, _ := s.policy.Window(level, s.clock.Now())
		used, err := s.ledger.CountOK(ctx, userID, kind, since)
		if err != nil {
			return fmt.Errorf("aiassist: count quota: %w", err)
		}
		if used >= s.policy.Limit(level, kind) {
			return apperr.Wrap(ErrQuotaExhausted, apperr.CodeQuotaExhausted, "AI quota exhausted.")
		}
		return nil
	})
}

func (s *QuotaService) record(ctx context.Context, userID string, kind domain.Kind, requestID string, usage domain.Usage, outcome domain.Outcome, cost int64) error {
	// The same per-user lock as check: a concurrent check sees this row only after commit,
	// so check and record never interleave inside one count.
	return s.txm.ReadWrite(ctx, userID, func(ctx context.Context) error {
		if err := s.ledger.LockUser(ctx, userID); err != nil {
			return fmt.Errorf("aiassist: lock quota: %w", err)
		}
		return s.ledger.Insert(ctx, UsageRecord{UserID: userID, Kind: kind, Usage: usage, CostMicroUSD: cost, Outcome: outcome, RequestID: requestID})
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
