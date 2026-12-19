package probe

import (
	"context"
	"errors"
	"testing"
	"time"
)

type checkerFunc func(context.Context, int) (bool, error)

func (f checkerFunc) HasActiveVersion(ctx context.Context, year int) (bool, error) {
	return f(ctx, year)
}

func TestCheckStartupPreservesProbeErrorAndSkipsWhenDisabled(t *testing.T) {
	wantErr := errors.New("database unavailable")
	status := CheckStartup(context.Background(), checkerFunc(func(ctx context.Context, _ int) (bool, error) {
		deadline, ok := ctx.Deadline()
		if !ok || time.Until(deadline) <= 0 || time.Until(deadline) > activeVersionCheckTimeout {
			t.Fatalf("probe context deadline = %v, present=%t", deadline, ok)
		}
		return false, wantErr
	}), 2027, true)
	if !errors.Is(status.Err, wantErr) || status.Reason != "corpus_unavailable" {
		t.Fatalf("status = %#v, want unavailable with underlying error", status)
	}
	called := false
	status = CheckStartup(context.Background(), checkerFunc(func(context.Context, int) (bool, error) {
		called = true
		return false, nil
	}), 2027, false)
	if called || status.Reason != "" {
		t.Fatalf("disabled startup check = %#v, called=%t", status, called)
	}
}
