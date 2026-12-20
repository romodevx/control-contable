package store

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

// mirrorSQL reads one user's row; RLS (cc_app) admits the context user's only.
const mirrorSQL = `SELECT user_id::text AS user_id, state, product_id, period, store, environment,
  rc_subscription_id, expires_at, will_renew, management_url, rc_state_at
FROM subscriptions WHERE user_id = ?`

// mirrorRow is a scanned subscriptions row.
type mirrorRow struct {
	UserID           string
	State            string
	ProductID        *string
	Period           *string
	Store            *string
	Environment      *string
	RcSubscriptionID *string
	ExpiresAt        *time.Time
	WillRenew        bool
	ManagementURL    *string
	RcStateAt        time.Time
}

// Mirrors implements usecase.MirrorReader over the cc_app unit of work.
type Mirrors struct{}

var _ usecase.MirrorReader = Mirrors{}

// NewMirrors returns the reader.
func NewMirrors() Mirrors { return Mirrors{} }

// Mirror implements usecase.MirrorReader.
func (Mirrors) Mirror(ctx context.Context, user domain.UserID) (usecase.Mirror, bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return usecase.Mirror{}, false, err
	}
	var rows []mirrorRow
	if err := db.Raw(mirrorSQL, string(user)).Scan(&rows).Error; err != nil {
		return usecase.Mirror{}, false, fmt.Errorf("subscriptions store: mirror: %w", err)
	}
	if len(rows) == 0 {
		return usecase.Mirror{}, false, nil
	}
	r := rows[0]
	return usecase.Mirror{
		UserID: domain.UserID(r.UserID), State: domain.PlanState(r.State), ProductID: r.ProductID, Period: r.Period,
		Store: r.Store, Environment: r.Environment, SubscriptionID: r.RcSubscriptionID, ExpiresAt: r.ExpiresAt,
		WillRenew: r.WillRenew, ManagementURL: r.ManagementURL, StateAt: r.RcStateAt,
	}, true, nil
}

// SyncKeys implements usecase.SyncKeys over the cc_webhook unit of work.
type SyncKeys struct{}

var _ usecase.SyncKeys = SyncKeys{}

// NewSyncKeys returns the store.
func NewSyncKeys() SyncKeys { return SyncKeys{} }

type syncKeyRow struct {
	LastSyncKeyHash []byte
	LastSyncedAt    *time.Time
}

// LastSyncKey implements usecase.SyncKeys.
func (SyncKeys) LastSyncKey(ctx context.Context, user domain.UserID) ([32]byte, time.Time, bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return [32]byte{}, time.Time{}, false, err
	}
	var rows []syncKeyRow
	err = db.Raw(`SELECT last_sync_key_hash, last_synced_at FROM subscriptions WHERE user_id = ?`, string(user)).Scan(&rows).Error
	if err != nil {
		return [32]byte{}, time.Time{}, false, fmt.Errorf("subscriptions store: last sync key: %w", err)
	}
	if len(rows) == 0 || len(rows[0].LastSyncKeyHash) != len([32]byte{}) || rows[0].LastSyncedAt == nil {
		return [32]byte{}, time.Time{}, false, nil
	}
	return [32]byte(rows[0].LastSyncKeyHash), *rows[0].LastSyncedAt, true, nil
}

// syncLockWait bounds the wait for another sync of the same user, which holds the
// lock across a RevenueCat read (3 s per attempt, a retry and a holder re-pull):
// shorter than cc_webhook's 30 s idle-in-transaction limit. A blocking lock would be
// cut by the pool's 2 s statement timeout, and repositories never change session
// settings (P0-30 D-3), so the lock is polled with a non-blocking try.
const (
	syncLockWait = 20 * time.Second
	syncLockPoll = 50 * time.Millisecond
)

// syncLockSQL tries the user's sync-key lock: a namespace apart from the state lock
// ('subscriptions:'), which the read's own units take while this one is held.
const syncLockSQL = `SELECT pg_try_advisory_xact_lock(hashtextextended('subscriptions-sync:' || ?, 0))`

// errSyncLockBusy is a sync of the same user that outlasted syncLockWait.
var errSyncLockBusy = errors.New("subscriptions store: another sync of this user is still running")

// Lock implements usecase.SyncKeys: the transaction-scoped per-user lock, polled
// for up to syncLockWait.
func (SyncKeys) Lock(ctx context.Context, user domain.UserID) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	deadline := time.Now().Add(syncLockWait)
	for {
		var held bool
		if err := db.Raw(syncLockSQL, string(user)).Scan(&held).Error; err != nil {
			return fmt.Errorf("subscriptions store: sync lock: %w", err)
		}
		if held {
			return nil
		}
		if time.Now().After(deadline) {
			return errSyncLockBusy
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(syncLockPoll):
		}
	}
}

// recordSyncKeySQL stores the key on the user's row, or creates the none row a read
// that wrote nothing leaves missing, at the read's instant (rc_state_at), so any
// later RevenueCat state supersedes it.
const recordSyncKeySQL = `INSERT INTO subscriptions (user_id, state, rc_state_at, last_sync_key_hash, last_synced_at)
VALUES (?, 'none', ?, ?, ?)
ON CONFLICT (user_id) DO UPDATE SET last_sync_key_hash = excluded.last_sync_key_hash,
  last_synced_at = excluded.last_synced_at`

// RecordSyncKey implements usecase.SyncKeys.
func (SyncKeys) RecordSyncKey(ctx context.Context, user domain.UserID, hash [32]byte, at, stateAt time.Time) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	err = db.Exec(recordSyncKeySQL, string(user), stateAt, bytea(hash[:]), at).Error
	if err != nil {
		return fmt.Errorf("subscriptions store: record sync key: %w", err)
	}
	return nil
}
