package rcv2

import (
	"context"
	"database/sql"
	"errors"
	"log/slog"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
)

const budgetKey = "all-revenuecat-reads"

// eventBudgetSpent is the metric line of a refused budget token (M7-4.5): the share
// that refused it and the read's purpose.
const eventBudgetSpent = "revenuecat_budget_spent"

// budgetDerivation keys the digests of the budget's bucket keys. The budget has one
// key (budgetKey), which is no personal data, so the derivation is public: it only
// has to be identical in the API and the worker, and the API's limiter secret (the
// email pepper) never reaches the worker.
const budgetDerivation = "control-contable/revenuecat-read-budget/v1"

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
	logger   *slog.Logger
}

type bucketTaker interface {
	Take(context.Context, string) (bool, time.Duration, error)
}

// NewBudgetStore is the rate-limit store of the RevenueCat budget over pool (cc_app in
// the API, cc_worker in the worker). Every process builds it the same way, so all of
// them spend from the same rate_limit_buckets rows.
func NewBudgetStore(pool *sql.DB, now func() time.Time) (*ratelimitpg.Store, error) {
	return ratelimitpg.NewStore(pool, []byte(budgetDerivation), now)
}

// NewSharedBudget reuses a Postgres rate-limit store. Every role's store must be
// built with the same secret so all processes spend from the same buckets.
func NewSharedBudget(store *ratelimitpg.Store) *SharedBudget {
	policies := SharedBudgetPolicies()
	return &SharedBudget{
		total: store.Bucket(policies["total"]), sync: store.Bucket(policies["sync"]),
		sweep: store.Bucket(policies["sweep"]), reserved: store.Bucket(policies["reserved"]),
		logger: slog.New(slog.DiscardHandler),
	}
}

func newSharedBudget(total, syncBucket, sweep, reserved bucketTaker) *SharedBudget {
	return &SharedBudget{total: total, sync: syncBucket, sweep: sweep, reserved: reserved, logger: slog.New(slog.DiscardHandler)}
}

// WithLogger sets the logger of the revenuecat_budget_spent line and returns b.
func (b *SharedBudget) WithLogger(logger *slog.Logger) *SharedBudget {
	if logger != nil {
		b.logger = logger
	}
	return b
}

// Take spends a workload token before a global token, so rejected sync traffic
// cannot consume the global capacity reserved for webhook/reconcile work.
func (b *SharedBudget) Take(ctx context.Context, purpose Purpose) (bool, time.Duration, error) {
	var share bucketTaker
	var name string
	switch purpose {
	case PurposeSync:
		share, name = b.sync, "sync"
	case PurposeSweep:
		share, name = b.sweep, "sweep"
	case PurposeWebhook, PurposeReconcile:
		share, name = b.reserved, "reserved"
	default:
		return false, 0, errUnknownPurpose
	}
	allowed, wait, err := share.Take(ctx, budgetKey)
	if err == nil && allowed {
		name = "total"
		allowed, wait, err = b.total.Take(ctx, budgetKey)
	}
	if err == nil && !allowed {
		b.logger.WarnContext(ctx, eventBudgetSpent, slog.String("event", eventBudgetSpent), slog.String("share", name),
			slog.String("purpose", string(purpose)))
	}
	return allowed, wait, err
}
