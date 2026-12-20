package usecase

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

// maxManagementURL is the subscriptions.management_url bound (CHECK and contract).
const maxManagementURL = 2048

// maxDirectoryBatch is subscription_existing_users' bound on ids per call.
const maxDirectoryBatch = 100

// Policy is the validated deployment configuration of the mapping (ADR-0019 D2, D7).
type Policy struct {
	// EntitlementKey is the RC entitlement lookup_key that grants pro.
	EntitlementKey string
	// ProductPeriods maps store product ids to weekly / monthly / yearly.
	ProductPeriods map[string]string
	// AcceptedEnvironments are SANDBOX and/or PRODUCTION (REVENUECAT_ACCEPTED_ENVIRONMENTS).
	AcceptedEnvironments []string
	// Production is APP_ENV=production: a sandbox subscription then grants only to an
	// allowlisted user (D7).
	Production bool
	// SandboxAllowlist holds the keyed hashes (UserHasher) of reviewer / tester users.
	SandboxAllowlist []string
}

// SyncDeps are the Syncer's ports.
type SyncDeps struct {
	Source    CustomerSource
	Units     tx.Manager       // cc_webhook, one ReadWrite per user
	System    tx.SystemManager // cc_webhook, the Directory's definers
	Directory Directory
	State     StateStore
	Hasher    UserHasher
	Policy    Policy
	Logger    *slog.Logger
}

// Syncer is the one write path of RevenueCat state (ADR-0019 D2, D3): sync, webhook
// processing and every reconcile read go through it.
type Syncer struct {
	source    CustomerSource
	units     tx.Manager
	system    tx.SystemManager
	directory Directory
	state     StateStore
	hasher    UserHasher
	policy    Policy
	logger    *slog.Logger
}

// NewSyncer checks the ports.
func NewSyncer(d SyncDeps) (*Syncer, error) {
	if d.Source == nil || d.Units == nil || d.System == nil || d.Directory == nil || d.State == nil || d.Hasher == nil {
		return nil, errors.New("subscriptions: syncer needs a source, both units of work, a directory, a store and a hasher")
	}
	if d.Policy.EntitlementKey == "" || len(d.Policy.AcceptedEnvironments) == 0 {
		return nil, errors.New("subscriptions: syncer needs the entitlement key and the accepted environments")
	}
	if d.Logger == nil {
		d.Logger = slog.New(slog.DiscardHandler)
	}
	return &Syncer{
		source: d.Source, units: d.Units, system: d.System, directory: d.Directory, state: d.State,
		hasher: d.Hasher, policy: d.Policy, logger: d.Logger,
	}, nil
}

// UserChange is what one read did to one user.
type UserChange struct {
	User domain.UserID
	// Applied is false when a read sent later was already stored (the guard).
	Applied bool
	Before  ProState
	After   ProState
}

// SyncResult is the outcome of one RevenueCat read applied to our users.
type SyncResult struct {
	Outcome domain.EventOutcome
	Plan    domain.Plan
	// ReadAt is the read's sent instant (rc_state_at when applied).
	ReadAt time.Time
	Users  []UserChange
}

// syncOptions narrow one sync.
type syncOptions struct {
	// noGrant applies the read as a revocation only (an event-level conflict).
	noGrant bool
	// holderRetried is set on the holder re-pull, so it never recurses.
	holderRetried bool
}

// SyncUser reads user's RevenueCat customer with no transaction held, then applies the
// read to every user it resolves to (ADR-0019 D2, D3). A spent budget share is
// domain.ErrReadBudgetSpent; a failed read is ErrUpstream; a subscription another user
// still holds after one holder re-pull is ErrHolderConflict.
func (s *Syncer) SyncUser(ctx context.Context, user domain.UserID, purpose domain.ReadPurpose) (SyncResult, error) {
	return s.sync(ctx, user, purpose, syncOptions{})
}

func (s *Syncer) sync(ctx context.Context, user domain.UserID, purpose domain.ReadPurpose, opts syncOptions) (SyncResult, error) {
	snapshot, err := s.source.GetSnapshot(ctx, string(user), purpose)
	if err != nil {
		if errors.Is(err, domain.ErrReadBudgetSpent) || errors.Is(err, context.Canceled) || errors.Is(err, context.DeadlineExceeded) {
			return SyncResult{}, err
		}
		return SyncResult{}, fmt.Errorf("%w: %w", ErrUpstream, err)
	}
	return s.apply(ctx, snapshot, purpose, opts)
}

func (s *Syncer) apply(ctx context.Context, snapshot domain.Snapshot, purpose domain.ReadPurpose, opts syncOptions) (SyncResult, error) {
	existing, err := s.existingUsers(ctx, identityIDs(snapshot.CustomerID, snapshot.Aliases))
	if err != nil {
		return SyncResult{}, err
	}
	decision := s.decide(snapshot, existing)
	if opts.noGrant {
		decision.Plan.GrantsPro = false
		decision.Actions = revokeAll(decision.Actions)
	}
	result := SyncResult{Outcome: decision.Outcome, Plan: decision.Plan, ReadAt: snapshot.ReadAt}
	if decision.Outcome == domain.OutcomeConflictMultiUser {
		s.logConflict(ctx, "pull", decision.Actions)
	}
	if decision.Plan.State != domain.StateNone && decision.Plan.ExpiresAt == nil {
		// A lifetime product we do not sell: a store-configuration bug, never an
		// open-ended grant (the domain stores it expired, no grant; ADR-0019 D2).
		s.logger.ErrorContext(ctx, "subscription_null_expiry", alertEvent("subscription_null_expiry"),
			slog.String("product_id", decision.Plan.ProductID))
	}
	for _, action := range revokesFirst(decision.Actions) {
		change, err := s.write(ctx, action, snapshot.ReadAt, decision.Plan)
		if errors.Is(err, ErrHolderConflict) && !opts.holderRetried {
			change, err = s.retryAfterHolder(ctx, action, snapshot.ReadAt, decision.Plan, purpose)
		}
		if err != nil {
			return result, err
		}
		result.Users = append(result.Users, change)
	}
	return result, nil
}

// decide applies DecidePull with the sandbox policy of the one resolved user (security
// review M7-2 W1: never once per process). A conflict or no match needs no policy.
func (s *Syncer) decide(snapshot domain.Snapshot, existing []domain.UserID) domain.PullDecision {
	decision := domain.DecidePull(snapshot, existing, s.mapping(domain.SandboxDenied))
	if decision.Outcome != domain.OutcomeProcessed || len(decision.Actions) != 1 {
		return decision
	}
	user := decision.Actions[0].UserID
	allowlisted := slices.Contains(s.policy.SandboxAllowlist, s.hasher.Hash(user))
	access := domain.SandboxAccessFor(s.policy.Production, allowlisted)
	if s.policy.Production && !allowlisted && hasSandboxEntitlement(snapshot, s.policy.EntitlementKey) {
		s.logger.Error("subscription_sandbox_not_allowlisted", alertEvent("subscription_sandbox_not_allowlisted"),
			slog.String("user_hash", s.hasher.Hash(user)))
	}
	if access == domain.SandboxDenied {
		return decision
	}
	decision = domain.DecidePull(snapshot, existing, s.mapping(access))
	if s.policy.Production && decision.Plan.GrantsPro && decision.Plan.Environment == sandboxEnvironment {
		// An allowlisted reviewer holds pro from a sandbox purchase in production.
		s.logger.Warn("subscription_sandbox_active", alertEvent("subscription_sandbox_active"),
			slog.String("user_hash", s.hasher.Hash(user)))
	}
	return decision
}

// sandboxEnvironment is a mapped plan's sandbox environment.
const sandboxEnvironment = "sandbox"

func (s *Syncer) mapping(sandbox domain.SandboxAccess) domain.MappingConfig {
	return domain.MappingConfig{
		EntitlementKey: s.policy.EntitlementKey, ProductPeriods: s.policy.ProductPeriods,
		AcceptedEnvironments: s.policy.AcceptedEnvironments, Sandbox: sandbox,
	}
}

// write applies one user's part of a read in a short transaction: lock, guarded upsert,
// and the pro write only when the upsert applied (ADR-0019 D3). No network I/O inside.
func (s *Syncer) write(ctx context.Context, action domain.UserAction, readAt time.Time, plan domain.Plan) (UserChange, error) {
	change := UserChange{User: action.UserID}
	err := s.units.ReadWrite(ctx, string(action.UserID), func(ctx context.Context) error {
		change = UserChange{User: action.UserID}
		if err := s.state.Lock(ctx, action.UserID); err != nil {
			return err
		}
		before, err := s.state.Pro(ctx, action.UserID)
		if err != nil {
			return err
		}
		change.Before, change.After = before, before
		applied, err := s.state.Upsert(ctx, mirrorOf(action.UserID, plan, readAt))
		if err != nil || !applied {
			return err
		}
		change.Applied = true
		change.After, err = s.writePro(ctx, action, plan, readAt, before)
		return err
	})
	if err != nil {
		return UserChange{User: action.UserID}, err
	}
	return change, nil
}

func (s *Syncer) writePro(ctx context.Context, action domain.UserAction, plan domain.Plan, readAt time.Time, before ProState) (ProState, error) {
	grant, ok := proGrantOf(plan, readAt)
	if action.Grant && ok {
		if err := s.state.GrantPro(ctx, action.UserID, grant); err != nil {
			return before, err
		}
		return ProState{Held: true, EndsAt: grant.EndsAt}, nil
	}
	if !before.Held {
		return before, nil
	}
	if err := s.state.RevokePro(ctx, action.UserID); err != nil {
		return before, err
	}
	return ProState{}, nil
}

// retryAfterHolder re-pulls the user that still holds the subscription under that
// user's own lock, then retries the grant once; it never overwrites the holder's row
// (ADR-0019 D3). A second conflict is left to the reconcile job.
func (s *Syncer) retryAfterHolder(ctx context.Context, action domain.UserAction, readAt time.Time, plan domain.Plan, purpose domain.ReadPurpose) (UserChange, error) {
	holder, found, err := s.proHolder(ctx, strings.TrimSpace(plan.SubscriptionID))
	if err != nil {
		return UserChange{User: action.UserID}, err
	}
	if found && holder != action.UserID {
		if _, err := s.sync(ctx, holder, purpose, syncOptions{holderRetried: true}); err != nil && !errors.Is(err, ErrHolderConflict) {
			return UserChange{User: action.UserID}, err
		}
	}
	change, err := s.write(ctx, action, readAt, plan)
	if errors.Is(err, ErrHolderConflict) {
		attrs := []any{alertEvent("subscription_holder_conflict"), slog.String("user_hash", s.hasher.Hash(action.UserID))}
		if found {
			attrs = append(attrs, slog.String("holder_hash", s.hasher.Hash(holder)))
		}
		s.logger.ErrorContext(ctx, "subscription_holder_conflict", attrs...)
	}
	return change, err
}

func (s *Syncer) existingUsers(ctx context.Context, ids []domain.UserID) ([]domain.UserID, error) {
	var found []domain.UserID
	err := s.system.System(ctx, func(ctx context.Context) error {
		found = nil
		for batch := range slices.Chunk(ids, maxDirectoryBatch) {
			users, err := s.directory.ExistingUsers(ctx, batch)
			if err != nil {
				return err
			}
			found = append(found, users...)
		}
		return nil
	})
	if err != nil {
		return nil, fmt.Errorf("subscriptions: resolve users: %w", err)
	}
	return found, nil
}

func (s *Syncer) proHolder(ctx context.Context, subscriptionID string) (domain.UserID, bool, error) {
	var holder domain.UserID
	var found bool
	err := s.system.System(ctx, func(ctx context.Context) error {
		var err error
		holder, found, err = s.directory.ProHolder(ctx, subscriptionID)
		return err
	})
	if err != nil {
		return "", false, fmt.Errorf("subscriptions: find holder: %w", err)
	}
	return holder, found, nil
}

func (s *Syncer) logConflict(ctx context.Context, path string, actions []domain.UserAction) {
	hashes := make([]string, 0, len(actions))
	for _, action := range actions {
		hashes = append(hashes, s.hasher.Hash(action.UserID))
	}
	s.logger.ErrorContext(ctx, "subscription_alias_conflict", alertEvent("subscription_alias_conflict"),
		slog.String("path", path), slog.Any("user_hashes", hashes))
}

// markAttempt records a failed read of user (StateStore.MarkAttempt) in the user's
// own unit of work.
func (s *Syncer) markAttempt(ctx context.Context, user domain.UserID, at time.Time) (int, error) {
	var failures int
	err := s.units.ReadWrite(ctx, string(user), func(ctx context.Context) error {
		var err error
		failures, err = s.state.MarkAttempt(ctx, user, at)
		return err
	})
	if err != nil {
		return 0, fmt.Errorf("subscriptions: mark attempt: %w", err)
	}
	return failures, nil
}

// alertEvent is the `event` attribute the log-match alert policies select on
// (infra/gcp/modules/app/monitoring.tf: jsonPayload.event); alerts land in M7-4.5.
func alertEvent(name string) slog.Attr { return slog.String("event", name) }

// identityIDs are the canonical UUIDs among a customer's id and aliases; anything
// else (an RC anonymous id) cannot be a user.
func identityIDs(customerID string, aliases []string) []domain.UserID {
	var ids []domain.UserID
	for _, raw := range append([]string{customerID}, aliases...) {
		if id, ok := canonicalUserID(raw); ok && !slices.Contains(ids, id) {
			ids = append(ids, id)
		}
	}
	return ids
}

func revokeAll(actions []domain.UserAction) []domain.UserAction {
	out := make([]domain.UserAction, len(actions))
	for i, action := range actions {
		out[i] = domain.UserAction{UserID: action.UserID}
	}
	return out
}

// revokesFirst orders revocations before grants, so the unique pro index never sees
// the destination before the source lets go (ADR-0019 D3).
func revokesFirst(actions []domain.UserAction) []domain.UserAction {
	out := slices.Clone(actions)
	slices.SortStableFunc(out, func(a, b domain.UserAction) int {
		switch {
		case a.Grant == b.Grant:
			return 0
		case !a.Grant:
			return -1
		default:
			return 1
		}
	})
	return out
}

func hasSandboxEntitlement(snapshot domain.Snapshot, key string) bool {
	return slices.ContainsFunc(snapshot.Subscriptions, func(sub domain.Subscription) bool {
		return strings.EqualFold(sub.Environment, "sandbox") && slices.Contains(sub.EntitlementKeys, key)
	})
}

// mirrorOf maps a plan to the subscriptions row. A plan with no finite expiry (a
// store-configuration bug, never granted) is stored as expired at the read.
func mirrorOf(user domain.UserID, plan domain.Plan, readAt time.Time) Mirror {
	m := Mirror{UserID: user, State: plan.State, StateAt: readAt}
	if plan.State == domain.StateNone || plan.State == "" {
		m.State = domain.StateNone
		return m
	}
	m.WillRenew = plan.WillRenew
	m.ProductID = nonEmpty(plan.ProductID)
	m.Period = plan.Period
	m.Store = nonEmpty(plan.Store)
	m.Environment = environmentOf(plan.Environment)
	m.SubscriptionID = nonEmpty(strings.TrimSpace(plan.SubscriptionID))
	m.ExpiresAt = plan.ExpiresAt
	if m.ExpiresAt == nil {
		at := readAt
		m.ExpiresAt = &at
	}
	if plan.ManagementURL != nil && len(*plan.ManagementURL) <= maxManagementURL {
		m.ManagementURL = plan.ManagementURL
	}
	return m
}

// proGrantOf is the pro row a granting plan writes; the RC subscription id is trimmed
// (security review M7-1 F6). A plan missing an id, product or expiry never grants.
func proGrantOf(plan domain.Plan, readAt time.Time) (ProGrant, bool) {
	subscriptionID := strings.TrimSpace(plan.SubscriptionID)
	if !plan.GrantsPro || plan.ExpiresAt == nil || subscriptionID == "" || plan.ProductID == "" {
		return ProGrant{}, false
	}
	return ProGrant{ProductID: plan.ProductID, SubscriptionID: subscriptionID, StartsAt: readAt, EndsAt: *plan.ExpiresAt}, true
}

func environmentOf(value string) *string {
	lower := strings.ToLower(value)
	if lower != "production" && lower != "sandbox" {
		return nil
	}
	return &lower
}

func nonEmpty(value string) *string {
	if value == "" {
		return nil
	}
	return &value
}

// canonicalUserID returns the lower-case form of a UUID-shaped string.
func canonicalUserID(raw string) (domain.UserID, bool) {
	value := raw
	if len(value) != 36 {
		return "", false
	}
	for i, char := range value {
		switch {
		case i == 8 || i == 13 || i == 18 || i == 23:
			if char != '-' {
				return "", false
			}
		case !strings.ContainsRune("0123456789abcdefABCDEF", char):
			return "", false
		}
	}
	return domain.UserID(strings.ToLower(value)), true
}
