package usecase

import (
	"sync"
	"testing"
)

func TestInFlightLimiterRemovesIdleUserAfterConcurrentRelease(t *testing.T) {
	limiter := NewInFlightLimiter(2)
	start := make(chan struct{})
	entered := make(chan struct{}, 2)
	releases := make(chan func(), 2)
	var wg sync.WaitGroup
	for range 2 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			release, err := limiter.Acquire("user")
			if err != nil {
				t.Errorf("Acquire() error = %v", err)
				return
			}
			entered <- struct{}{}
			releases <- release
			<-start
		}()
	}
	<-entered
	<-entered
	firstRelease := <-releases
	secondRelease := <-releases
	firstRelease()
	secondRelease()
	close(start)
	wg.Wait()

	limiter.mu.Lock()
	defer limiter.mu.Unlock()
	if len(limiter.users) != 0 {
		t.Fatalf("idle user entries remain: %d", len(limiter.users))
	}
}
