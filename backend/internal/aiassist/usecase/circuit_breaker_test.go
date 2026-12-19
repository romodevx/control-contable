package usecase

import (
	"bytes"
	"context"
	"fmt"
	"log/slog"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

func TestCircuitBreakerOpenHalfOpenClose(t *testing.T) {
	var logs bytes.Buffer
	clk := &breakerTestClock{now: time.Date(2026, 12, 18, 0, 0, 0, 0, time.UTC)}
	breaker, err := NewCircuitBreaker(2, time.Minute, clk, slog.New(slog.NewJSONHandler(&logs, nil)))
	require.NoError(t, err)
	providerErr := fmt.Errorf("%w: HTTP 529", domain.ErrUnavailable)
	call := func(err error) func(context.Context) error { return func(context.Context) error { return err } }
	require.ErrorIs(t, breaker.Do(context.Background(), call(providerErr)), providerErr)
	require.ErrorIs(t, breaker.Do(context.Background(), call(providerErr)), providerErr)
	require.ErrorIs(t, breaker.Do(context.Background(), call(nil)), ErrCircuitOpen)
	clk.Advance(time.Minute)
	require.NoError(t, breaker.Do(context.Background(), call(nil)))
	require.NoError(t, breaker.Do(context.Background(), call(nil)))
	require.Contains(t, logs.String(), `"event":"ai_circuit_opened"`)
	require.Contains(t, logs.String(), `"severity":"ERROR"`)
	require.Contains(t, logs.String(), `"failure_count":2`)
	require.Contains(t, logs.String(), `"event":"ai_circuit_closed"`)
}

func TestCircuitBreakerConcurrentHalfOpenAllowsOneProbe(t *testing.T) {
	clk := &breakerTestClock{now: time.Date(2026, 12, 18, 0, 0, 0, 0, time.UTC)}
	breaker, err := NewCircuitBreaker(1, time.Second, clk)
	require.NoError(t, err)
	require.Error(t, breaker.Do(context.Background(), func(context.Context) error { return domain.ErrUnavailable }))
	clk.Advance(time.Second)
	started := make(chan struct{})
	finish := make(chan struct{})
	var wg sync.WaitGroup
	wg.Add(1)
	go func() {
		defer wg.Done()
		_ = breaker.Do(context.Background(), func(context.Context) error { close(started); <-finish; return nil })
	}()
	<-started
	require.ErrorIs(t, breaker.Do(context.Background(), func(context.Context) error { return nil }), ErrCircuitOpen)
	close(finish)
	wg.Wait()
}

// Only provider-side failures trip the shared breaker; errors a single user can
// cause (unreadable or refused documents, cancelled requests) must not cut AI
// off for everyone.
func TestCircuitBreakerIgnoresUserCausedErrors(t *testing.T) {
	cancelled, cancel := context.WithCancel(context.Background())
	cancel()
	tests := []struct {
		name string
		ctx  context.Context
		err  error
	}{
		{name: "not readable", ctx: context.Background(), err: fmt.Errorf("%w: HTTP 400", domain.ErrNotReadable)},
		{name: "refused", ctx: context.Background(), err: domain.ErrRefused},
		{name: "unsupported file", ctx: context.Background(), err: domain.ErrUnsupportedFile},
		{name: "client cancelled", ctx: cancelled, err: fmt.Errorf("%w: request failed", domain.ErrUnavailable)},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			clk := &breakerTestClock{now: time.Date(2026, 12, 18, 0, 0, 0, 0, time.UTC)}
			breaker, err := NewCircuitBreaker(1, time.Minute, clk)
			require.NoError(t, err)
			require.ErrorIs(t, breaker.Do(tt.ctx, func(context.Context) error { return tt.err }), tt.err)
			require.NoError(t, breaker.Do(context.Background(), func(context.Context) error { return nil }))
		})
	}
}

func TestCircuitBreakerCountsMisconfiguredProvider(t *testing.T) {
	clk := &breakerTestClock{now: time.Date(2026, 12, 18, 0, 0, 0, 0, time.UTC)}
	breaker, err := NewCircuitBreaker(1, time.Minute, clk)
	require.NoError(t, err)
	require.Error(t, breaker.Do(context.Background(), func(context.Context) error { return domain.ErrProviderMisconfigured }))
	require.ErrorIs(t, breaker.Do(context.Background(), func(context.Context) error { return nil }), ErrCircuitOpen)
}

func TestCircuitGroundedClassifierUsesSharedBreaker(t *testing.T) {
	clk := &breakerTestClock{now: time.Date(2026, 12, 18, 0, 0, 0, 0, time.UTC)}
	breaker, err := NewCircuitBreaker(1, time.Minute, clk)
	require.NoError(t, err)
	provider := &groundedClassifierStub{err: domain.ErrUnavailable}
	classifier := CircuitGroundedClassifier{Provider: provider, Breaker: breaker}
	_, _, err = classifier.ClassifyGrounded(context.Background(), "expense", "activity", []string{"services"}, nil, "haiku")
	require.ErrorIs(t, err, domain.ErrUnavailable)
	_, _, err = classifier.ClassifyGrounded(context.Background(), "expense", "activity", []string{"services"}, nil, "haiku")
	require.ErrorIs(t, err, domain.ErrUnavailable)
	require.Equal(t, 1, provider.calls, "open circuit rejects before the provider call")
}

type groundedClassifierStub struct {
	calls int
	err   error
}

func (s *groundedClassifierStub) ClassifyGrounded(context.Context, string, string, []string, []GroundingPassage, string) (GroundedClassification, domain.Usage, error) {
	s.calls++
	return GroundedClassification{}, domain.Usage{}, s.err
}

// A call that started before the circuit opened must not clear the half-open
// probe slot when it finishes late, or a second probe would be admitted.
func TestCircuitBreakerStaleCallDoesNotReleaseProbe(t *testing.T) {
	clk := &breakerTestClock{now: time.Date(2026, 12, 18, 0, 0, 0, 0, time.UTC)}
	breaker, err := NewCircuitBreaker(1, time.Second, clk)
	require.NoError(t, err)
	staleStarted, staleFinish := make(chan struct{}), make(chan struct{})
	probeStarted, probeFinish := make(chan struct{}), make(chan struct{})
	var staleDone, wg sync.WaitGroup
	staleDone.Add(1)
	wg.Add(1)
	go func() {
		defer staleDone.Done()
		_ = breaker.Do(context.Background(), func(context.Context) error { close(staleStarted); <-staleFinish; return nil })
	}()
	<-staleStarted
	require.Error(t, breaker.Do(context.Background(), func(context.Context) error { return domain.ErrUnavailable }))
	clk.Advance(time.Second)
	go func() {
		defer wg.Done()
		_ = breaker.Do(context.Background(), func(context.Context) error { close(probeStarted); <-probeFinish; return nil })
	}()
	<-probeStarted
	close(staleFinish)
	staleDone.Wait()
	require.ErrorIs(t, breaker.Do(context.Background(), func(context.Context) error { return nil }), ErrCircuitOpen)
	close(probeFinish)
	wg.Wait()
	require.NoError(t, breaker.Do(context.Background(), func(context.Context) error { return nil }))
}

// A panicking probe must free the probe slot so the circuit can recover.
func TestCircuitBreakerPanickingProbeReleasesSlot(t *testing.T) {
	clk := &breakerTestClock{now: time.Date(2026, 12, 18, 0, 0, 0, 0, time.UTC)}
	breaker, err := NewCircuitBreaker(1, time.Second, clk)
	require.NoError(t, err)
	require.Error(t, breaker.Do(context.Background(), func(context.Context) error { return domain.ErrUnavailable }))
	clk.Advance(time.Second)
	require.Panics(t, func() {
		_ = breaker.Do(context.Background(), func(context.Context) error { panic("provider bug") })
	})
	require.NoError(t, breaker.Do(context.Background(), func(context.Context) error { return nil }))
}

// A probe whose caller gave up leaves the circuit open but lets the next call probe.
func TestCircuitBreakerCancelledProbeKeepsCircuitOpen(t *testing.T) {
	clk := &breakerTestClock{now: time.Date(2026, 12, 18, 0, 0, 0, 0, time.UTC)}
	breaker, err := NewCircuitBreaker(1, time.Second, clk)
	require.NoError(t, err)
	require.Error(t, breaker.Do(context.Background(), func(context.Context) error { return domain.ErrUnavailable }))
	clk.Advance(time.Second)
	cancelled, cancel := context.WithCancel(context.Background())
	cancel()
	require.Error(t, breaker.Do(cancelled, func(context.Context) error { return context.Canceled }))
	require.NoError(t, breaker.Do(context.Background(), func(context.Context) error { return nil }))
}

type breakerTestClock struct {
	mu  sync.Mutex
	now time.Time
}

func (c *breakerTestClock) Now() time.Time { c.mu.Lock(); defer c.mu.Unlock(); return c.now }
func (c *breakerTestClock) Advance(d time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.now = c.now.Add(d)
}
