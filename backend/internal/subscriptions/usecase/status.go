package usecase

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"golang.org/x/sync/singleflight"

	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

// syncKeyWindow is how long a sync's Idempotency-Key replays the stored status
// (contract syncSubscription: 24 hours).
const syncKeyWindow = 24 * time.Hour

// ErrSyncUnavailable reports a sync whose RevenueCat read failed (outage, breaker
// open, timeout): the contract's 503 upstream_unavailable; the client keeps its last
// status.
var ErrSyncUnavailable = errors.New("subscriptions: revenuecat is unavailable for sync")

// MirrorReader reads the caller's own subscriptions row inside the caller's unit of
// work (cc_app: RLS admits the own row only).
type MirrorReader interface {
	Mirror(ctx context.Context, user domain.UserID) (Mirror, bool, error)
}

// AccessViewer is the access policy's client view (access.Policy.View); it joins the
// caller's unit of work.
type AccessViewer interface {
	View(ctx context.Context, userID string) (access.View, error)
}

// StatusPlan is the contract's SubscriptionPlan: the stored plan of the last
// RevenueCat read, ended plans included so the app can explain why access ended.
type StatusPlan struct {
	ProductID     string
	Period        *string
	Store         string
	State         domain.PlanState
	ExpiresAt     time.Time
	WillRenew     bool
	ManagementURL *string
	Sandbox       bool
}

// Status is the contract's SubscriptionStatus.
type Status struct {
	Access access.View
	// Plan is nil before any read, for state none and for a row that cannot be
	// shown whole.
	Plan *StatusPlan
	// SyncedAt is the stored read's sent instant (rc_state_at); nil before any read.
	SyncedAt *time.Time
}

// StatusReader is getSubscription (M7-4.1): one cc_app read-only unit of work over
// the caller's mirror row and the access policy.
type StatusReader struct {
	units   tx.Manager
	mirrors MirrorReader
	access  AccessViewer
}

// NewStatusReader checks the ports. units must be the shared cc_app manager, so the
// access policy joins the same transaction.
func NewStatusReader(units tx.Manager, mirrors MirrorReader, viewer AccessViewer) (*StatusReader, error) {
	if units == nil || mirrors == nil || viewer == nil {
		return nil, errors.New("subscriptions: the status reader needs the cc_app units, the mirror and the access view")
	}
	return &StatusReader{units: units, mirrors: mirrors, access: viewer}, nil
}

// Get returns user's status: O(1) indexed reads.
func (r *StatusReader) Get(ctx context.Context, user domain.UserID) (Status, error) {
	var status Status
	err := r.units.ReadOnly(ctx, string(user), func(ctx context.Context) error {
		mirror, found, err := r.mirrors.Mirror(ctx, user)
		if err != nil {
			return fmt.Errorf("subscriptions: read mirror: %w", err)
		}
		view, err := r.access.View(ctx, string(user))
		if err != nil {
			return fmt.Errorf("subscriptions: read access: %w", err)
		}
		status = Status{Access: view}
		if found {
			at := mirror.StateAt
			status.SyncedAt = &at
			status.Plan = planOf(mirror)
		}
		return nil
	})
	if err != nil {
		return Status{}, err
	}
	return status, nil
}

// planOf maps a stored row to the contract plan. A none row, or one missing the
// product, store or expiry the contract requires, shows no plan rather than half of
// one (the CHECKs make that unreachable; this keeps the contract valid regardless).
func planOf(m Mirror) *StatusPlan {
	if m.State == domain.StateNone || m.ProductID == nil || m.Store == nil || m.ExpiresAt == nil {
		return nil
	}
	return &StatusPlan{
		ProductID: *m.ProductID, Period: m.Period, Store: *m.Store, State: m.State, ExpiresAt: *m.ExpiresAt,
		WillRenew: m.WillRenew, ManagementURL: m.ManagementURL, Sandbox: m.Environment != nil && *m.Environment == "sandbox",
	}
}

// UserSyncer is SyncUser (the Syncer), the one write path of RevenueCat state.
type UserSyncer interface {
	SyncUser(ctx context.Context, user domain.UserID, purpose domain.ReadPurpose) (SyncResult, error)
}

// SyncKeys stores the SHA-256 of the caller's last sync Idempotency-Key on the
// caller's mirror row (subscriptions.last_sync_key_hash / last_synced_at), inside the
// caller's cc_webhook unit of work. The raw key is never stored.
type SyncKeys interface {
	LastSyncKey(ctx context.Context, user domain.UserID) (hash [32]byte, at time.Time, found bool, err error)
	// RecordSyncKey stores the key on the caller's mirror row, creating a none row at
	// stateAt (the read's instant) when the read wrote none.
	RecordSyncKey(ctx context.Context, user domain.UserID, hash [32]byte, at, stateAt time.Time) error
}

// SubscriptionSyncDeps are SubscriptionSync's ports.
type SubscriptionSyncDeps struct {
	Syncer UserSyncer
	Units  tx.Manager // cc_webhook, the caller's ReadOnly / ReadWrite
	Keys   SyncKeys
	Status *StatusReader
	Hasher UserHasher
	Now    func() time.Time
	Logger *slog.Logger
}

// SubscriptionSync is syncSubscription (M7-4.2): the app's pull after a purchase or a
// restore, for the token's user only.
type SubscriptionSync struct {
	syncer UserSyncer
	units  tx.Manager
	keys   SyncKeys
	status *StatusReader
	hasher UserHasher
	now    func() time.Time
	logger *slog.Logger
	// flights joins concurrent reads for one (user, key hash).
	flights singleflight.Group
	// pullTimeout bounds a shared read; sharedPullTimeout outside tests.
	pullTimeout time.Duration
}

// sharedPullTimeout bounds the shared sync read, which runs detached from its
// callers' cancellation: a hung read must still end and free its flight.
const sharedPullTimeout = 30 * time.Second

// NewSubscriptionSync checks the ports.
func NewSubscriptionSync(d SubscriptionSyncDeps) (*SubscriptionSync, error) {
	if d.Syncer == nil || d.Units == nil || d.Keys == nil || d.Status == nil || d.Hasher == nil || d.Now == nil {
		return nil, errors.New("subscriptions: sync needs the syncer, the cc_webhook units, the key store, the status reader, a hasher and a clock")
	}
	if d.Logger == nil {
		d.Logger = slog.New(slog.DiscardHandler)
	}
	return &SubscriptionSync{
		syncer: d.Syncer, units: d.Units, keys: d.Keys, status: d.Status, hasher: d.Hasher, now: d.Now, logger: d.Logger,
		pullTimeout: sharedPullTimeout,
	}, nil
}

// Sync replays the stored status when key is the caller's last sync key within 24
// hours; otherwise it reads RevenueCat for the caller (ADR-0019 D2, the sync share of
// the D8 budget), records the key in a short unit of work and answers the status.
// The read never runs inside a unit of work (threat model T8, T13). Concurrent
// requests with one key in this process share one read (singleflight on user and key
// hash); across instances a duplicate read is harmless, since SyncUser is idempotent
// and monotonic (code review M7-4 N1). A spent share is the domain.BudgetSpentError
// (429); a failed read is ErrSyncUnavailable (503). A holder conflict (the
// subscription is still another user's) answers the stored status without recording
// the key, so a retry pulls again; the syncer has already raised its alert.
func (s *SubscriptionSync) Sync(ctx context.Context, user domain.UserID, key string) (Status, error) {
	hash := sha256.Sum256([]byte(key))
	replay, err := s.isReplay(ctx, user, hash)
	if err != nil {
		return Status{}, err
	}
	if replay {
		s.log(ctx, user, true, "replayed")
		return s.status.Get(ctx, user)
	}
	flight := string(user) + ":" + hex.EncodeToString(hash[:])
	// The shared read runs on a context the first caller's cancellation cannot end,
	// bounded by pullTimeout.
	_, err, _ = s.flights.Do(flight, func() (any, error) {
		pullCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), s.pullTimeout)
		defer cancel()
		return nil, s.pull(pullCtx, user, hash)
	})
	if err != nil {
		return Status{}, err
	}
	return s.status.Get(ctx, user)
}

func (s *SubscriptionSync) isReplay(ctx context.Context, user domain.UserID, hash [32]byte) (bool, error) {
	var replay bool
	err := s.units.ReadOnly(ctx, string(user), func(ctx context.Context) error {
		stored, at, found, err := s.keys.LastSyncKey(ctx, user)
		replay = err == nil && found && stored == hash && s.now().Sub(at) < syncKeyWindow
		return err
	})
	if err != nil {
		return false, fmt.Errorf("subscriptions: read sync key: %w", err)
	}
	return replay, nil
}

// pull reads RevenueCat for user outside any unit of work, then records the key.
func (s *SubscriptionSync) pull(ctx context.Context, user domain.UserID, hash [32]byte) error {
	result, err := s.syncer.SyncUser(ctx, user, domain.PurposeSync)
	switch {
	case err == nil:
		if err := s.recordKey(ctx, user, hash, result.ReadAt); err != nil {
			return err
		}
		s.log(ctx, user, false, "synced")
		return nil
	case errors.Is(err, ErrHolderConflict):
		s.log(ctx, user, false, "holder_conflict")
		return nil
	case errors.Is(err, domain.ErrReadBudgetSpent):
		s.log(ctx, user, false, "budget_spent")
		return err
	case errors.Is(err, ErrUpstream), errors.Is(err, context.DeadlineExceeded):
		s.log(ctx, user, false, "unavailable")
		return fmt.Errorf("%w: %w", ErrSyncUnavailable, err)
	default:
		return err
	}
}

func (s *SubscriptionSync) recordKey(ctx context.Context, user domain.UserID, hash [32]byte, readAt time.Time) error {
	err := s.units.ReadWrite(ctx, string(user), func(ctx context.Context) error {
		return s.keys.RecordSyncKey(ctx, user, hash, s.now(), readAt)
	})
	if err != nil {
		return fmt.Errorf("subscriptions: record sync key: %w", err)
	}
	return nil
}

// log writes the sync metric line: keyed user hash, never the id or the key.
func (s *SubscriptionSync) log(ctx context.Context, user domain.UserID, replay bool, outcome string) {
	s.logger.InfoContext(ctx, "subscription_sync", slog.String("event", "subscription_sync"),
		slog.Bool("replay", replay), slog.String("outcome", outcome), slog.String("user_hash", s.hasher.Hash(user)))
}
