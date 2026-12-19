package upload

import (
	"context"
	"errors"
)

// DecodeSemaphore bounds concurrent full image decodes in this process.
type DecodeSemaphore struct{ slots chan struct{} }

// NewDecodeSemaphore creates a process-wide decode limiter with the given capacity.
func NewDecodeSemaphore(limit int) *DecodeSemaphore {
	if limit < 1 {
		limit = 1
	}
	return &DecodeSemaphore{slots: make(chan struct{}, limit)}
}

// Acquire waits for a decode slot and returns an idempotent release function.
func (s *DecodeSemaphore) Acquire(ctx context.Context) (func(), error) {
	if s == nil {
		return nil, errors.New("aiassist: decode semaphore is nil")
	}
	select {
	case s.slots <- struct{}{}:
		return func() { <-s.slots }, nil
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}
