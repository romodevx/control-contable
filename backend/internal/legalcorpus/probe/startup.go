// Package probe defines the read-only startup check for active legal corpus data.
package probe

import (
	"context"
	"time"
)

const activeVersionCheckTimeout = 3 * time.Second

// ActiveVersionChecker reports whether a fiscal year has an active corpus version.
type ActiveVersionChecker interface {
	HasActiveVersion(context.Context, int) (bool, error)
}

// Status records why advice must remain rules-only for a fiscal year.
type Status struct {
	FiscalYear int
	Reason     string
	Err        error
}

// CheckStartup checks the active corpus with a bounded query and honors the module flag.
func CheckStartup(ctx context.Context, checker ActiveVersionChecker, fiscalYear int, enabled bool) Status {
	if !enabled {
		return Status{FiscalYear: fiscalYear}
	}
	checkCtx, cancel := context.WithTimeout(ctx, activeVersionCheckTimeout)
	defer cancel()
	exists, err := checker.HasActiveVersion(checkCtx, fiscalYear)
	if err != nil {
		return Status{FiscalYear: fiscalYear, Reason: "corpus_unavailable", Err: err}
	}
	if !exists {
		return Status{FiscalYear: fiscalYear, Reason: "corpus_missing"}
	}
	return Status{FiscalYear: fiscalYear}
}
