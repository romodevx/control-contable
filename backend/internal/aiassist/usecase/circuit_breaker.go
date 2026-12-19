package usecase

import (
	"context"
	"errors"
	"fmt"
	"sync"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
)

// ErrCircuitOpen identifies requests refused while the provider circuit is open.
var ErrCircuitOpen = errors.New("aiassist: provider circuit is open")

// CircuitBreaker serializes state transitions while allowing provider calls to
// run without holding its mutex. One probe is admitted after the cooldown.
type CircuitBreaker struct {
	mu        sync.Mutex
	clock     clock.Clock
	threshold int
	cooldown  time.Duration
	failures  int
	openedAt  time.Time
	open      bool
	probe     bool
}

// NewCircuitBreaker constructs a breaker with a consecutive failure threshold.
func NewCircuitBreaker(threshold int, cooldown time.Duration, clk clock.Clock) (*CircuitBreaker, error) {
	if threshold < 1 || cooldown <= 0 || clk == nil {
		return nil, errors.New("aiassist: invalid circuit breaker configuration")
	}
	return &CircuitBreaker{threshold: threshold, cooldown: cooldown, clock: clk}, nil
}

// Do runs call unless the circuit is open or its half-open probe is in flight.
func (b *CircuitBreaker) Do(ctx context.Context, call func(context.Context) error) error {
	if call == nil {
		return errors.New("aiassist: nil provider call")
	}
	b.mu.Lock()
	if b.open {
		if b.clock.Now().Before(b.openedAt.Add(b.cooldown)) || b.probe {
			b.mu.Unlock()
			return ErrCircuitOpen
		}
		b.probe = true
	}
	b.mu.Unlock()
	err := call(ctx)
	b.mu.Lock()
	defer b.mu.Unlock()
	b.probe = false
	if !isProviderFailure(ctx, err) {
		// The provider answered (or the caller gave up): it is reachable.
		if err == nil || ctx.Err() == nil {
			b.failures, b.open = 0, false
		}
		return err
	}
	b.failures++
	if b.failures >= b.threshold {
		b.open, b.openedAt = true, b.clock.Now()
	}
	return err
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
