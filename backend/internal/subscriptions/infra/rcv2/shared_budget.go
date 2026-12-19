package rcv2

import (
	"context"
	"errors"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
)

const budgetKey = "all-revenuecat-reads"

var errUnknownPurpose = errors.New("unknown revenuecat request purpose")

// SharedBudgetPolicies split the RC v2 432 rpm self-cap into the D8 class
// shares. The scopes live in the existing rate_limit_buckets table.
func SharedBudgetPolicies() map[string]ratelimit.Policy {
	return map[string]ratelimit.Policy{
		"total":    ratelimit.PerWindow("revenuecat_v2", 432, time.Minute),
		"sync":     ratelimit.PerWindow("revenuecat_v2_sync", 96, time.Minute),
		"sweep":    ratelimit.PerWindow("revenuecat_v2_sweep", 120, time.Minute),
		"reserved": ratelimit.PerWindow("revenuecat_v2_reserved", 216, time.Minute),
	}
}

// SharedBudget composes the existing Postgres GCRA buckets (no new table). The
// cc_worker and cc_webhook grants and scope-limited policies come from migration
// 20261220000300_revenuecat_budget_roles. It spends the class share before the
// global scope so exhausted sync traffic cannot consume reserved global capacity.
type SharedBudget struct {
	total    bucketTaker
	sync     bucketTaker
	sweep    bucketTaker
	reserved bucketTaker
}

type bucketTaker interface {
	Take(context.Context, string) (bool, time.Duration, error)
}

// NewSharedBudget reuses a Postgres rate-limit store. Every role's store must be
// built with the same secret so all processes spend from the same buckets.
func NewSharedBudget(store *ratelimitpg.Store) *SharedBudget {
	policies := SharedBudgetPolicies()
	return &SharedBudget{
		total: store.Bucket(policies["total"]), sync: store.Bucket(policies["sync"]),
		sweep: store.Bucket(policies["sweep"]), reserved: store.Bucket(policies["reserved"]),
	}
}

func newSharedBudget(total, syncBucket, sweep, reserved bucketTaker) *SharedBudget {
	return &SharedBudget{total: total, sync: syncBucket, sweep: sweep, reserved: reserved}
}

// Take spends a workload token before a global token, so rejected sync traffic
// cannot consume the global capacity reserved for webhook/reconcile work.
func (b *SharedBudget) Take(ctx context.Context, purpose Purpose) (bool, time.Duration, error) {
	var share bucketTaker
	switch purpose {
	case PurposeSync:
		share = b.sync
	case PurposeSweep:
		share = b.sweep
	case PurposeWebhook, PurposeReconcile:
		share = b.reserved
	default:
		return false, 0, errUnknownPurpose
	}
	allowed, wait, err := share.Take(ctx, budgetKey)
	if err != nil || !allowed {
		return allowed, wait, err
	}
	return b.total.Take(ctx, budgetKey)
}
