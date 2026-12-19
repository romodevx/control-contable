package usecase

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"sync"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
)

// ErrCircuitOpen identifies requests refused while the provider circuit is open.
var ErrCircuitOpen = errors.New("aiassist: provider circuit is open")

// CircuitBreaker serializes state transitions while allowing provider calls to
// run without holding its mutex. One probe is admitted after the cooldown.
//
// Every open or close bumps generation; a call that finishes after the state it
// started in has changed is stale and does not move the counters, so a late
// answer can neither release the probe slot nor re-trip a freshly closed circuit.
type CircuitBreaker struct {
	mu         sync.Mutex
	clock      clock.Clock
	threshold  int
	cooldown   time.Duration
	failures   int
	openedAt   time.Time
	open       bool
	probe      bool
	generation uint64
	logger     *slog.Logger
}

// NewCircuitBreaker constructs a breaker with a consecutive failure threshold.
func NewCircuitBreaker(threshold int, cooldown time.Duration, clk clock.Clock, loggers ...*slog.Logger) (*CircuitBreaker, error) {
	if threshold < 1 || cooldown <= 0 || clk == nil {
		return nil, errors.New("aiassist: invalid circuit breaker configuration")
	}
	logger := slog.Default()
	if len(loggers) > 0 && loggers[0] != nil {
		logger = loggers[0]
	}
	return &CircuitBreaker{threshold: threshold, cooldown: cooldown, clock: clk, logger: logger}, nil
}

// Do runs call unless the circuit is open or its half-open probe is in flight.
func (b *CircuitBreaker) Do(ctx context.Context, call func(context.Context) error) error {
	if call == nil {
		return errors.New("aiassist: nil provider call")
	}
	isProbe, generation, err := b.admit()
	if err != nil {
		return err
	}
	completed := false
	defer func() {
		if !completed { // call panicked: free the probe slot, count nothing
			b.release(isProbe)
		}
	}()
	err = call(ctx)
	completed = true
	b.settle(ctx, isProbe, generation, err)
	return err
}

func (b *CircuitBreaker) admit() (isProbe bool, generation uint64, err error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.open {
		if b.probe || b.clock.Now().Before(b.openedAt.Add(b.cooldown)) {
			return false, 0, ErrCircuitOpen
		}
		b.probe = true
		isProbe = true
	}
	return isProbe, b.generation, nil
}

func (b *CircuitBreaker) release(isProbe bool) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if isProbe {
		b.probe = false
	}
}

func (b *CircuitBreaker) settle(ctx context.Context, isProbe bool, generation uint64, err error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if isProbe {
		b.probe = false
	}
	if generation != b.generation {
		return // stale: the circuit changed state while this call was in flight
	}
	switch {
	case isProviderFailure(ctx, err):
		b.failures++
		if isProbe || b.failures >= b.threshold {
			b.open, b.openedAt = true, b.clock.Now()
			b.generation++
			b.logger.ErrorContext(context.WithoutCancel(ctx), "AI provider circuit opened", slog.String("event", "ai_circuit_opened"), slog.String("severity", "ERROR"), slog.Int("failure_count", b.failures))
		}
	case err == nil || ctx.Err() == nil:
		// The provider answered: it is reachable.
		b.failures = 0
		if b.open {
			b.open = false
			b.generation++
			b.logger.InfoContext(context.WithoutCancel(ctx), "AI provider circuit closed", slog.String("event", "ai_circuit_closed"))
		}
	}
	// A caller that gave up tells us nothing; a cancelled probe leaves the circuit
	// open with the slot freed, so the next call probes.
}

// isProviderFailure reports whether err means the provider itself is failing.
// Errors one user can cause (unreadable or refused documents, cancelled
// requests) never count, so no single user can open the shared circuit.
func isProviderFailure(ctx context.Context, err error) bool {
	if err == nil || ctx.Err() != nil {
		return false
	}
	return errors.Is(err, domain.ErrUnavailable) || errors.Is(err, domain.ErrProviderMisconfigured)
}

// CircuitCategoryClassifier applies the shared provider breaker to advice
// classification and maps an open circuit to the existing unavailable error.
type CircuitCategoryClassifier struct {
	Provider CategoryClassifier
	Breaker  *CircuitBreaker
}

// CircuitGroundedClassifier applies the shared provider breaker to grounded advice.
type CircuitGroundedClassifier struct {
	Provider GroundedClassifier
	Breaker  *CircuitBreaker
}

// CircuitActivityClassifier applies the shared provider breaker to suggestions.
type CircuitActivityClassifier struct {
	Provider ActivityClassifier
	Breaker  *CircuitBreaker
}

// CircuitDocumentReader applies the same provider circuit to document extraction.
type CircuitDocumentReader struct {
	Provider DocumentReader
	Breaker  *CircuitBreaker
}

// Read extracts through the provider circuit breaker.
func (c CircuitDocumentReader) Read(ctx context.Context, document domain.Document, model string, codes []string) (domain.RawDraft, domain.Usage, error) {
	var result domain.RawDraft
	var usage domain.Usage
	err := c.Breaker.Do(ctx, func(callCtx context.Context) error {
		var callErr error
		result, usage, callErr = c.Provider.Read(callCtx, document, model, codes)
		return callErr
	})
	if errors.Is(err, ErrCircuitOpen) {
		return domain.RawDraft{}, domain.Usage{}, domain.ErrUnavailable
	}
	if err != nil {
		return domain.RawDraft{}, usage, fmt.Errorf("aiassist: extraction provider: %w", err)
	}
	return result, usage, nil
}

// Classify classifies through the provider circuit breaker.
func (c CircuitCategoryClassifier) Classify(ctx context.Context, description string, codes []string, model string) (Classification, domain.Usage, error) {
	var result Classification
	var usage domain.Usage
	err := c.Breaker.Do(ctx, func(callCtx context.Context) error {
		var callErr error
		result, usage, callErr = c.Provider.Classify(callCtx, description, codes, model)
		return callErr
	})
	if errors.Is(err, ErrCircuitOpen) {
		return Classification{}, domain.Usage{}, domain.ErrUnavailable
	}
	if err != nil {
		return Classification{}, usage, fmt.Errorf("aiassist: classification provider: %w", err)
	}
	return result, usage, nil
}

// ClassifyGrounded classifies through the shared provider circuit breaker.
func (c CircuitGroundedClassifier) ClassifyGrounded(ctx context.Context, description, activity string, categories []string, passages []GroundingPassage, model string) (GroundedClassification, domain.Usage, error) {
	var result GroundedClassification
	var usage domain.Usage
	err := c.Breaker.Do(ctx, func(callCtx context.Context) error {
		var callErr error
		result, usage, callErr = c.Provider.ClassifyGrounded(callCtx, description, activity, categories, passages, model)
		return callErr
	})
	if errors.Is(err, ErrCircuitOpen) {
		return GroundedClassification{}, domain.Usage{}, domain.ErrUnavailable
	}
	if err != nil {
		return GroundedClassification{}, usage, fmt.Errorf("aiassist: grounded classification provider: %w", err)
	}
	return result, usage, nil
}

// SuggestActivities sends catalog suggestions through the provider circuit breaker.
func (c CircuitActivityClassifier) SuggestActivities(ctx context.Context, description string, codes []string, model string) ([]ActivityClassification, domain.Usage, error) {
	var result []ActivityClassification
	var usage domain.Usage
	err := c.Breaker.Do(ctx, func(callCtx context.Context) error {
		var callErr error
		result, usage, callErr = c.Provider.SuggestActivities(callCtx, description, codes, model)
		return callErr
	})
	if errors.Is(err, ErrCircuitOpen) {
		return nil, domain.Usage{}, domain.ErrUnavailable
	}
	if err != nil {
		return nil, usage, fmt.Errorf("aiassist: activity suggestion provider: %w", err)
	}
	return result, usage, nil
}
