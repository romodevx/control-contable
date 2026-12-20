// Package store is the subscriptions persistence over GORM (ADR-0019): the RC mirror
// and the pro entitlement as cc_webhook under RLS, the user directory through
// cc_webhook's SECURITY DEFINER functions, and the webhook inbox.
//
// Every method reads its transaction from the context (pgdb.Conn); the use cases open
// the units of work.
package store

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

// proSubscriptionIndex is the unique index of one RC subscription per pro holder.
const proSubscriptionIndex = "entitlements_pro_subscription_key"

const sqlstateUniqueViolation = "23505"

// lockSQL serialises every write of one user's RevenueCat state (ADR-0019 D3). The
// namespace keeps it apart from other per-user advisory locks.
const lockSQL = `SELECT pg_advisory_xact_lock(hashtextextended('subscriptions:' || ?, 0))`

// upsertSQL applies a read only when it was sent after the stored one.
const upsertSQL = `
INSERT INTO subscriptions (user_id, state, product_id, period, store, environment, rc_subscription_id,
  expires_at, will_renew, management_url, rc_state_at, last_full_read_at, last_attempt_at, read_failures)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
ON CONFLICT (user_id) DO UPDATE SET
  state = excluded.state, product_id = excluded.product_id, period = excluded.period,
  store = excluded.store, environment = excluded.environment,
  rc_subscription_id = excluded.rc_subscription_id, expires_at = excluded.expires_at,
  will_renew = excluded.will_renew, management_url = excluded.management_url,
  rc_state_at = excluded.rc_state_at, last_full_read_at = excluded.last_full_read_at,
  last_attempt_at = GREATEST(subscriptions.last_attempt_at, excluded.last_attempt_at), read_failures = 0
WHERE subscriptions.rc_state_at < excluded.rc_state_at
RETURNING user_id`

// grantSQL inserts or renews the user's pro row; the original start is kept.
const grantSQL = `
INSERT INTO entitlements (user_id, kind, source, starts_at, ends_at, rc_product_id, rc_original_transaction_id)
VALUES (?, 'pro', 'revenuecat', ?, ?, ?, ?)
ON CONFLICT (user_id, kind) DO UPDATE SET
  ends_at = excluded.ends_at, rc_product_id = excluded.rc_product_id,
  rc_original_transaction_id = excluded.rc_original_transaction_id`

// State implements usecase.StateStore.
type State struct{}

var _ usecase.StateStore = State{}

// NewState returns the store.
func NewState() State { return State{} }

// Lock implements usecase.StateStore.
func (State) Lock(ctx context.Context, user domain.UserID) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	if err := db.Exec(lockSQL, string(user)).Error; err != nil {
		return fmt.Errorf("subscriptions store: lock: %w", err)
	}
	return nil
}

// StateAt implements usecase.StateStore.
func (State) StateAt(ctx context.Context, user domain.UserID) (time.Time, bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return time.Time{}, false, err
	}
	var at []time.Time
	if err := db.Raw(`SELECT rc_state_at FROM subscriptions WHERE user_id = ?`, string(user)).Scan(&at).Error; err != nil {
		return time.Time{}, false, fmt.Errorf("subscriptions store: state at: %w", err)
	}
	if len(at) == 0 {
		return time.Time{}, false, nil
	}
	return at[0], true, nil
}

// Upsert implements usecase.StateStore.
func (State) Upsert(ctx context.Context, m usecase.Mirror) (bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return false, err
	}
	var applied []string
	err = db.Raw(upsertSQL,
		string(m.UserID), string(m.State), m.ProductID, m.Period, m.Store, m.Environment, m.SubscriptionID,
		m.ExpiresAt, m.WillRenew, m.ManagementURL, m.StateAt, m.StateAt, m.StateAt,
	).Scan(&applied).Error
	if err != nil {
		return false, fmt.Errorf("subscriptions store: upsert: %w", err)
	}
	return len(applied) == 1, nil
}

// Pro implements usecase.StateStore.
func (State) Pro(ctx context.Context, user domain.UserID) (usecase.ProState, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return usecase.ProState{}, err
	}
	var ends []time.Time
	err = db.Raw(`SELECT ends_at FROM entitlements WHERE user_id = ? AND kind = 'pro'`, string(user)).Scan(&ends).Error
	if err != nil {
		return usecase.ProState{}, fmt.Errorf("subscriptions store: pro: %w", err)
	}
	if len(ends) == 0 {
		return usecase.ProState{}, nil
	}
	return usecase.ProState{Held: true, EndsAt: ends[0]}, nil
}

// GrantPro implements usecase.StateStore. A subscription id another user holds is
// usecase.ErrHolderConflict; the failed statement aborts the transaction, so the use
// case's unit of work rolls the whole write back.
func (State) GrantPro(ctx context.Context, user domain.UserID, grant usecase.ProGrant) error {
	if err := pgdb.SetAuditSource(ctx, pgdb.AuditSourceRevenueCat); err != nil {
		return err
	}
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	err = db.Exec(grantSQL, string(user), grant.StartsAt, grant.EndsAt, grant.ProductID, grant.SubscriptionID).Error
	if isHolderConflict(err) {
		return usecase.ErrHolderConflict
	}
	if err != nil {
		return fmt.Errorf("subscriptions store: grant pro: %w", err)
	}
	return nil
}

// RevokePro implements usecase.StateStore.
func (State) RevokePro(ctx context.Context, user domain.UserID) error {
	if err := pgdb.SetAuditSource(ctx, pgdb.AuditSourceRevenueCat); err != nil {
		return err
	}
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	if err := db.Exec(`DELETE FROM entitlements WHERE user_id = ? AND kind = 'pro'`, string(user)).Error; err != nil {
		return fmt.Errorf("subscriptions store: revoke pro: %w", err)
	}
	return nil
}

// markAttemptSQL records a failed reconcile read (N1): the user moves behind everyone
// else in the stalest-first lists and its consecutive failures grow.
const markAttemptSQL = `UPDATE subscriptions SET last_attempt_at = ?, read_failures = LEAST(read_failures + 1, 1000000)
WHERE user_id = ? RETURNING read_failures`

// MarkAttempt implements usecase.StateStore.
func (State) MarkAttempt(ctx context.Context, user domain.UserID, at time.Time) (int, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return 0, err
	}
	var failures []int
	if err := db.Raw(markAttemptSQL, at, string(user)).Scan(&failures).Error; err != nil {
		return 0, fmt.Errorf("subscriptions store: mark attempt: %w", err)
	}
	if len(failures) == 0 {
		return 0, nil
	}
	return failures[0], nil
}

// sqlstateCheckViolation is check_violation.
const sqlstateCheckViolation = "23514"

func isCheckViolation(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == sqlstateCheckViolation
}

func isHolderConflict(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == sqlstateUniqueViolation && pgErr.ConstraintName == proSubscriptionIndex
}

// Directory implements usecase.Directory over cc_webhook's definers (it reads no users
// row and no other user's entitlement itself).
type Directory struct{}

var _ usecase.Directory = Directory{}

// NewDirectory returns the directory.
func NewDirectory() Directory { return Directory{} }

// ExistingUsers implements usecase.Directory.
func (Directory) ExistingUsers(ctx context.Context, ids []domain.UserID) ([]domain.UserID, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return nil, err
	}
	var found []string
	err = db.Raw(`SELECT unnest(subscription_existing_users(CAST(? AS uuid[])))::text`, uuidArray(ids)).Scan(&found).Error
	if err != nil {
		return nil, fmt.Errorf("subscriptions store: existing users: %w", err)
	}
	users := make([]domain.UserID, len(found))
	for i, id := range found {
		users[i] = domain.UserID(id)
	}
	return users, nil
}

// ProHolder implements usecase.Directory.
func (Directory) ProHolder(ctx context.Context, subscriptionID string) (domain.UserID, bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return "", false, err
	}
	var holder sql.NullString
	if err := db.Raw(`SELECT subscription_pro_holder(?)::text`, subscriptionID).Scan(&holder).Error; err != nil {
		return "", false, fmt.Errorf("subscriptions store: pro holder: %w", err)
	}
	return domain.UserID(holder.String), holder.Valid, nil
}

// uuidArray is a uuid[] literal argument. GORM expands a bare slice into one
// placeholder per element, so the array goes as one text value; the ids are canonical
// UUIDs, re-parsed here, so they need no quoting.
type uuidArray []domain.UserID

// Value implements driver.Valuer.
func (a uuidArray) Value() (driver.Value, error) {
	parts := make([]string, len(a))
	for i, id := range a {
		parsed, err := uuid.Parse(string(id))
		if err != nil {
			return nil, fmt.Errorf("subscriptions store: user id: %w", err)
		}
		parts[i] = parsed.String()
	}
	return "{" + strings.Join(parts, ",") + "}", nil
}

// bytea is a bytea argument GORM does not expand.
type bytea []byte

// Value implements driver.Valuer.
func (b bytea) Value() (driver.Value, error) { return []byte(b), nil }
