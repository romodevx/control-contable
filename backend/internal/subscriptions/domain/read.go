package domain

import (
	"errors"
	"fmt"
	"time"
)

// ReadPurpose names the RevenueCat budget share a customer read spends (ADR-0019 D8).
type ReadPurpose string

const (
	// PurposeWebhook is the pull after a webhook event (reserved share).
	PurposeWebhook ReadPurpose = "webhook"
	// PurposeSync is the app's post-purchase sync (sync share).
	PurposeSync ReadPurpose = "sync"
	// PurposeReconcile is the worker's backlog, near-expiry and re-enable reads (reserved share).
	PurposeReconcile ReadPurpose = "reconcile"
	// PurposeSweep is the worker's daily sweep (sweep share, lowest priority).
	PurposeSweep ReadPurpose = "sweep"
)

// ErrReadBudgetSpent reports that the RevenueCat read budget of a purpose is spent for
// now. It is never an RC outage: callers yield (sweep), answer 429 (sync) or retry
// later (webhook, reconcile).
var ErrReadBudgetSpent = errors.New("revenuecat read budget spent")

// BudgetSpentError is ErrReadBudgetSpent with the wait the shared bucket reported.
type BudgetSpentError struct {
	RetryAfter time.Duration
}

func (e *BudgetSpentError) Error() string {
	return fmt.Sprintf("%s: retry after %s", ErrReadBudgetSpent, e.RetryAfter)
}

// Is makes errors.Is(err, ErrReadBudgetSpent) hold.
func (e *BudgetSpentError) Is(target error) bool { return target == ErrReadBudgetSpent }
