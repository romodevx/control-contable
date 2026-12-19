package usecase

import (
	"context"
	"fmt"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

func TestCircuitBreakerOpenHalfOpenClose(t *testing.T) {
	clk := &breakerTestClock{now: time.Date(2026, 12, 18, 0, 0, 0, 0, time.UTC)}
	breaker, err := NewCircuitBreaker(2, time.Minute, clk)
	require.NoError(t, err)
	providerErr := fmt.Errorf("%w: HTTP 529", domain.ErrUnavailable)
	call := func(err error) func(context.Context) error { return func(context.Context) error { return err } }
	require.ErrorIs(t, breaker.Do(context.Background(), call(providerErr)), providerErr)
	require.ErrorIs(t, breaker.Do(context.Background(), call(providerErr)), providerErr)
	require.ErrorIs(t, breaker.Do(context.Background(), call(nil)), ErrCircuitOpen)
	clk.Advance(time.Minute)
	require.NoError(t, breaker.Do(context.Background(), call(nil)))
	require.NoError(t, breaker.Do(context.Background(), call(nil)))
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
