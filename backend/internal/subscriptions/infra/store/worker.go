package store

import (
	"context"
	"database/sql"
	"fmt"
	"strconv"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

// Worker implements usecase.Candidates and usecase.Purger over the cc_worker
// definers (subscription_reconcile_users, subscription_sweep_stats and the purges).
type Worker struct{}

var (
	_ usecase.Candidates = Worker{}
	_ usecase.Purger     = Worker{}
)

// NewWorker returns the worker store.
func NewWorker() Worker { return Worker{} }

// Users implements usecase.Candidates.
func (Worker) Users(ctx context.Context, mode usecase.CandidateMode, horizon time.Duration, after domain.UserID, limit int) ([]domain.UserID, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return nil, err
	}
	var cursor any
	if after != "" {
		cursor = string(after)
	}
	interval := strconv.FormatInt(int64(horizon/time.Second), 10) + " seconds"
	var ids []string
	err = db.Raw(`SELECT unnest(subscription_reconcile_users(?, CAST(? AS interval), CAST(? AS uuid), ?))::text`,
		string(mode), interval, cursor, limit).Scan(&ids).Error
	if err != nil {
		return nil, fmt.Errorf("subscriptions store: %s candidates: %w", mode, err)
	}
	users := make([]domain.UserID, len(ids))
	for i, id := range ids {
		users[i] = domain.UserID(id)
	}
	return users, nil
}

// SweepStats implements usecase.Candidates.
func (Worker) SweepStats(ctx context.Context) (int, *time.Time, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return 0, nil, err
	}
	var row struct {
		Active       int
		OldestReadAt sql.NullTime
	}
	if err := db.Raw(`SELECT active, oldest_read_at FROM subscription_sweep_stats()`).Scan(&row).Error; err != nil {
		return 0, nil, fmt.Errorf("subscriptions store: sweep stats: %w", err)
	}
	if !row.OldestReadAt.Valid {
		return row.Active, nil, nil
	}
	return row.Active, &row.OldestReadAt.Time, nil
}

// PurgeEvents implements usecase.Purger.
func (Worker) PurgeEvents(ctx context.Context, days int) (int, error) {
	return purge(ctx, `SELECT purge_revenuecat_events(?)`, days)
}

// PurgeAudit implements usecase.Purger.
func (Worker) PurgeAudit(ctx context.Context, days int) (int, error) {
	return purge(ctx, `SELECT purge_entitlement_audit(?)`, days)
}

func purge(ctx context.Context, query string, days int) (int, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return 0, err
	}
	var n int
	if err := db.Raw(query, days).Scan(&n).Error; err != nil {
		return 0, fmt.Errorf("subscriptions store: purge: %w", err)
	}
	return n, nil
}
