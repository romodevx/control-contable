// Package usecase holds the subscriptions use cases (ADR-0019): the one write path
// SyncUser, webhook ingestion (IngestEvent) and the worker's reconcile and purge jobs.
//
// Every write follows "poke and pull" (D2) and the read-outside-the-transaction rule
// (D3): the RevenueCat read happens with no database transaction held, then a short
// per-user transaction on the cc_webhook pool takes the user's advisory lock and applies
// the read only if it was sent after the stored one (rc_state_at).
package usecase

import (
	"context"
	"errors"
	"time"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

// CustomerSource reads one RevenueCat customer (ADR-0019 D2). Snapshot.ReadAt is the
// instant the first request was sent, recorded before any byte left. A spent budget
// share is domain.ErrReadBudgetSpent; anything else is an upstream failure.
type CustomerSource interface {
	GetSnapshot(ctx context.Context, customerID string, purpose domain.ReadPurpose) (domain.Snapshot, error)
}

// Directory answers cross-user questions through SECURITY DEFINER functions, inside a
// System unit of work on the cc_webhook pool (cc_webhook reads no users row).
type Directory interface {
	// ExistingUsers returns, sorted, the ids among ids that are users (at most 100 ids).
	ExistingUsers(ctx context.Context, ids []domain.UserID) ([]domain.UserID, error)
	// ProHolder returns the user holding pro for a RevenueCat subscription id.
	ProHolder(ctx context.Context, subscriptionID string) (domain.UserID, bool, error)
}

// Mirror is one user's subscriptions row: the mapped plan of one RevenueCat read.
type Mirror struct {
	UserID         domain.UserID
	State          domain.PlanState
	ProductID      *string
	Period         *string
	Store          *string
	Environment    *string
	SubscriptionID *string
	ExpiresAt      *time.Time
	WillRenew      bool
	ManagementURL  *string
	// StateAt is the read's sent instant (rc_state_at, the monotonic guard).
	StateAt time.Time
}

// ProGrant is the pro entitlement a read grants.
type ProGrant struct {
	ProductID      string
	SubscriptionID string
	StartsAt       time.Time
	EndsAt         time.Time
}

// ProState is a user's pro entitlement as stored, if any.
type ProState struct {
	Held   bool
	EndsAt time.Time
}

// StateStore writes the RC mirror and the pro entitlement. Every method runs inside the
// user's ReadWrite unit of work on the cc_webhook pool (RLS: the context user only).
type StateStore interface {
	// Lock takes the user's transaction-scoped advisory lock (ADR-0019 D3).
	Lock(ctx context.Context, user domain.UserID) error
	// StateAt returns the stored rc_state_at, if the user has a mirror row.
	StateAt(ctx context.Context, user domain.UserID) (time.Time, bool, error)
	// Upsert writes m only when m.StateAt is after the stored rc_state_at; it reports
	// whether it applied.
	Upsert(ctx context.Context, m Mirror) (bool, error)
	// Pro returns the user's pro entitlement.
	Pro(ctx context.Context, user domain.UserID) (ProState, error)
	// GrantPro inserts or updates the user's pro row with audit source revenuecat. A
	// subscription id another user holds is ErrHolderConflict.
	GrantPro(ctx context.Context, user domain.UserID, grant ProGrant) error
	// RevokePro deletes the user's pro row with audit source revenuecat.
	RevokePro(ctx context.Context, user domain.UserID) error
	// MarkAttempt records a failed reconcile read at at (last_attempt_at) and returns
	// the user's consecutive failures; a stored read resets them. A user with no
	// mirror row has nothing to mark (0).
	MarkAttempt(ctx context.Context, user domain.UserID, at time.Time) (int, error)
}

// UserHasher is the keyed hash every log line and the sandbox allowlist use instead of
// a user id (threat model T7).
type UserHasher interface {
	Hash(user domain.UserID) string
}

var (
	// ErrHolderConflict reports a pro grant whose RevenueCat subscription another user
	// still holds (the unique pro index, ADR-0019 D3).
	ErrHolderConflict = errors.New("subscriptions: another user holds this subscription")
	// ErrUpstream reports a failed RevenueCat read (outage, breaker, bad key).
	ErrUpstream = errors.New("subscriptions: revenuecat read failed")
)
