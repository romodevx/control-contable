// Package domain contains pure subscription state and user-resolution rules.
package domain

import (
	"slices"
	"strings"
	"time"
)

// UserID is a canonical UUID identifying an application user.
type UserID string

// PlanState is the user-facing state mapped from a RevenueCat subscription.
type PlanState string

const (
	// StateNone means no matching subscription exists.
	StateNone PlanState = "none"
	// StateActive grants pro until its finite expiry.
	StateActive PlanState = "active"
	// StateGracePeriod grants pro until its finite grace expiry.
	StateGracePeriod PlanState = "grace_period"
	// StateBillingRetry describes a suspended subscription during retry.
	StateBillingRetry PlanState = "billing_retry"
	// StatePaused describes a paused subscription that does not grant access.
	StatePaused PlanState = "paused"
	// StateExpired describes a subscription that does not grant access.
	StateExpired PlanState = "expired"
)

// Snapshot is one server-side customer read and its subscription set.
type Snapshot struct {
	CustomerID    string
	Aliases       []string
	ReadAt        time.Time
	Subscriptions []Subscription
}

// Subscription is the allowlisted RevenueCat state needed for access decisions.
type Subscription struct {
	ID        string
	ProductID string
	// EntitlementKeys are the RevenueCat entitlement lookup_keys (e.g. "pro") attached
	// to the subscription, never RC's opaque entitlement ids ("entl…").
	EntitlementKeys []string
	Store           string
	Environment     string
	State           PlanState
	GivesAccess     bool
	WillRenew       bool
	// ExpiresAt is RC's ends_at: the end of the latest billing period.
	ExpiresAt *time.Time
	// GracePeriodExpiresAt is set only while RC reports in_grace_period: the
	// customer's active_entitlements[].expires_at for this subscription's
	// entitlements, which RC extends to the store's grace deadline.
	GracePeriodExpiresAt *time.Time
	ManagementURL        *string
	ProductChangeID      string
}

// SandboxAccess is the per-user sandbox policy. Its zero value denies, so a caller
// that forgets to decide never grants sandbox access (fail closed).
type SandboxAccess int

const (
	// SandboxDenied never grants pro from a sandbox subscription.
	SandboxDenied SandboxAccess = iota
	// SandboxCapped grants pro from a sandbox subscription for at most MaxSandboxAccess.
	SandboxCapped
)

const (
	// MaxSandboxAccess is the ADR-0019 D7 cap on sandbox access from the RC read.
	MaxSandboxAccess = 24 * time.Hour
	// MaxGraceAfterPeriodEnd bounds a grace deadline past ends_at (the longest store
	// billing grace, Google Play's 30 days), so a bad deadline cannot grant open-ended.
	MaxGraceAfterPeriodEnd = 30 * 24 * time.Hour
	// SupersededMargin is the ADR-0019 D3 RC propagation margin for stale events.
	SupersededMargin = 5 * time.Minute
)

// SandboxAccessFor applies ADR-0019 D7: in production a sandbox subscription grants
// only to an allowlisted reviewer or tester; elsewhere every sandbox grant is capped.
func SandboxAccessFor(production, allowlisted bool) SandboxAccess {
	if production && !allowlisted {
		return SandboxDenied
	}
	return SandboxCapped
}

// MappingConfig carries validated deployment rules used to map a snapshot.
type MappingConfig struct {
	// EntitlementKey is the RC entitlement lookup_key that grants pro.
	EntitlementKey       string
	ProductPeriods       map[string]string
	AcceptedEnvironments []string
	Sandbox              SandboxAccess
	// SandboxCap shortens the sandbox cap; zero, negative or above
	// MaxSandboxAccess means MaxSandboxAccess.
	SandboxCap time.Duration
}

// Plan is the selected subscription summary and its access decision.
type Plan struct {
	SubscriptionID string
	ProductID      string
	Period         *string
	Store          string
	Environment    string
	State          PlanState
	ExpiresAt      *time.Time
	WillRenew      bool
	ManagementURL  *string
	GrantsPro      bool
}

// MapSnapshot selects the best matching entitlement plan. Unknown product ids are
// retained for display with a nil period, while unaccepted environments, unsupported
// stores and denied sandbox subscriptions fail closed.
func MapSnapshot(snapshot Snapshot, cfg MappingConfig) Plan {
	best := Plan{State: StateNone}
	bestExpiry := time.Time{}
	for _, sub := range snapshot.Subscriptions {
		if !eligible(sub, cfg) {
			continue
		}
		plan := mapSubscription(sub, snapshot.ReadAt, cfg)
		expiry := time.Time{}
		if plan.ExpiresAt != nil {
			expiry = *plan.ExpiresAt
		}
		if best.State == StateNone || plan.GrantsPro && !best.GrantsPro || plan.GrantsPro == best.GrantsPro && expiry.After(bestExpiry) {
			best = plan
			bestExpiry = expiry
		}
	}
	return best
}

func eligible(sub Subscription, cfg MappingConfig) bool {
	if !slices.Contains(sub.EntitlementKeys, cfg.EntitlementKey) || !accepted(sub.Environment, cfg.AcceptedEnvironments) {
		return false
	}
	if sub.Store != "app_store" && sub.Store != "play_store" {
		return false
	}
	return !isSandbox(sub) || cfg.Sandbox == SandboxCapped
}

func isSandbox(sub Subscription) bool { return strings.EqualFold(sub.Environment, "sandbox") }

func mapSubscription(sub Subscription, readAt time.Time, cfg MappingConfig) Plan {
	state := sub.State
	if state == "" && sub.GivesAccess {
		state = StateActive
	}
	plan := Plan{
		SubscriptionID: sub.ID,
		ProductID:      sub.ProductID,
		Store:          sub.Store,
		Environment:    sub.Environment,
		State:          state,
		WillRenew:      sub.WillRenew,
		ManagementURL:  sub.ManagementURL,
	}
	if period, ok := cfg.ProductPeriods[sub.ProductID]; ok {
		plan.Period = &period
	}
	if sub.ExpiresAt == nil {
		if state == StateActive || state == StateGracePeriod || state == "" {
			plan.State = StateExpired
		}
		return plan
	}
	expiry := accessEnd(sub, state)
	if isSandbox(sub) {
		capAt := readAt.Add(sandboxCap(cfg.SandboxCap))
		if expiry.After(capAt) {
			expiry = capAt
		}
	}
	plan.ExpiresAt = &expiry
	if !expiry.After(readAt) {
		plan.State = StateExpired
		return plan
	}
	plan.GrantsPro = sub.GivesAccess && (state == StateActive || state == StateGracePeriod)
	return plan
}

// accessEnd is ends_at, extended during an access-granting grace period to RC's
// grace deadline, bounded by MaxGraceAfterPeriodEnd past ends_at.
func accessEnd(sub Subscription, state PlanState) time.Time {
	expiry := *sub.ExpiresAt
	if state != StateGracePeriod || !sub.GivesAccess || sub.GracePeriodExpiresAt == nil {
		return expiry
	}
	grace := *sub.GracePeriodExpiresAt
	if limit := expiry.Add(MaxGraceAfterPeriodEnd); grace.After(limit) {
		grace = limit
	}
	if grace.After(expiry) {
		return grace
	}
	return expiry
}

func sandboxCap(configured time.Duration) time.Duration {
	if configured <= 0 || configured > MaxSandboxAccess {
		return MaxSandboxAccess
	}
	return configured
}

func accepted(environment string, allowlist []string) bool {
	for _, acceptedEnvironment := range allowlist {
		if strings.EqualFold(environment, acceptedEnvironment) {
			return true
		}
	}
	return false
}

// EventOutcome is the terminal or retryable result of handling a RevenueCat event.
type EventOutcome string

const (
	// OutcomeProcessed means the current RevenueCat read was applied.
	OutcomeProcessed EventOutcome = "processed"
	// OutcomeSuperseded means a newer read already includes this event.
	OutcomeSuperseded EventOutcome = "superseded"
	// OutcomeSkippedTest means the RevenueCat test event is ignored.
	OutcomeSkippedTest EventOutcome = "skipped_test"
	// OutcomeSkippedEnvironment means the event environment is not accepted.
	OutcomeSkippedEnvironment EventOutcome = "skipped_environment"
	// OutcomeSkippedAnonymous means no UUID app user id was present.
	OutcomeSkippedAnonymous EventOutcome = "skipped_anonymous"
	// OutcomeSkippedUnknownUser means no event identity maps to a user.
	OutcomeSkippedUnknownUser EventOutcome = "skipped_unknown_user"
	// OutcomeConflictMultiUser means multiple users matched one customer.
	OutcomeConflictMultiUser EventOutcome = "conflict_multi_user"
	// OutcomeFailedUpstream means RevenueCat failed and processing should retry.
	OutcomeFailedUpstream EventOutcome = "failed_upstream"
)

// Event is the allowlisted event data used to decide whether a pull is needed.
type Event struct {
	Type        string
	Environment string
	EventAt     time.Time
}

// EventOutcomeFor marks an event superseded when a later read includes it with
// the five-minute RevenueCat propagation margin from ADR-0019 D3.
func EventOutcomeFor(event Event, acceptedEnvironments []string, stateAt time.Time) EventOutcome {
	if strings.EqualFold(event.Type, "TEST") {
		return OutcomeSkippedTest
	}
	if !accepted(event.Environment, acceptedEnvironments) {
		return OutcomeSkippedEnvironment
	}
	if !event.EventAt.IsZero() && event.EventAt.Add(SupersededMargin).Before(stateAt) {
		return OutcomeSuperseded
	}
	return OutcomeProcessed
}

// UserSetInput contains the RC identities and known app users for one event.
type UserSetInput struct {
	AppUserID         string
	OriginalAppUserID string
	Aliases           []string
	TransferredFrom   []string
	TransferredTo     []string
	ExistingUsers     []UserID
}

// UserAction is an ordered revocation or grant for one application user.
type UserAction struct {
	UserID UserID
	Grant  bool
}

// UserResolution contains resolved users, their ordered actions, and outcome.
type UserResolution struct {
	Outcome EventOutcome
	UserIDs []UserID
	Actions []UserAction
}

// ResolveUsers filters RC identities to known UUIDs. Explicit transfers are ordered
// source-first. More than one recipient (the identity set minus the transfer
// sources, plus the transfer destinations) is a conflict: every matched user is
// revoked and none is granted.
func ResolveUsers(input UserSetInput) UserResolution {
	known := knownUsers(input.ExistingUsers)
	identityIDs, identityInvalid := resolveIDs(append([]string{input.AppUserID, input.OriginalAppUserID}, input.Aliases...), known)
	fromIDs, _ := resolveIDs(input.TransferredFrom, known)
	toIDs, _ := resolveIDs(input.TransferredTo, known)
	all := union(identityIDs, fromIDs, toIDs)
	if len(all) == 0 {
		return UserResolution{Outcome: skippedOutcome(identityInvalid)}
	}
	recipients := union(without(identityIDs, fromIDs), toIDs)
	if len(recipients) > 1 {
		return conflict(all)
	}
	if len(fromIDs) == 0 && len(toIDs) == 0 {
		return UserResolution{Outcome: OutcomeProcessed, UserIDs: identityIDs, Actions: actions(identityIDs, true)}
	}
	acts := make([]UserAction, 0, len(fromIDs)+len(toIDs))
	for _, id := range fromIDs {
		acts = append(acts, UserAction{UserID: id})
	}
	for _, id := range toIDs {
		acts = append(acts, UserAction{UserID: id, Grant: true})
	}
	return UserResolution{Outcome: OutcomeProcessed, UserIDs: union(fromIDs, toIDs), Actions: acts}
}

// PullDecision is the result of applying one customer read to our users.
type PullDecision struct {
	Outcome EventOutcome
	Plan    Plan
	// Actions has one entry per matched user: Grant is true only when the single
	// matched user is granted pro by Plan.
	Actions []UserAction
}

// DecidePull applies the ADR-0019 D2 multi-user rule to every pull (sync, sweep,
// reconcile and the per-user pull after an event): the customer id and its aliases
// are intersected with existing users; more than one match grants none and revokes
// all (conflict_multi_user). existing holds the users found for those ids.
func DecidePull(snapshot Snapshot, existing []UserID, cfg MappingConfig) PullDecision {
	ids, invalid := resolveIDs(append([]string{snapshot.CustomerID}, snapshot.Aliases...), knownUsers(existing))
	switch len(ids) {
	case 0:
		return PullDecision{Outcome: skippedOutcome(invalid)}
	case 1:
		plan := MapSnapshot(snapshot, cfg)
		return PullDecision{Outcome: OutcomeProcessed, Plan: plan, Actions: []UserAction{{UserID: ids[0], Grant: plan.GrantsPro}}}
	default:
		plan := MapSnapshot(snapshot, cfg)
		plan.GrantsPro = false
		return PullDecision{Outcome: OutcomeConflictMultiUser, Plan: plan, Actions: actions(ids, false)}
	}
}

func conflict(ids []UserID) UserResolution {
	return UserResolution{Outcome: OutcomeConflictMultiUser, UserIDs: ids, Actions: actions(ids, false)}
}

func skippedOutcome(invalidIdentity bool) EventOutcome {
	if invalidIdentity {
		return OutcomeSkippedAnonymous
	}
	return OutcomeSkippedUnknownUser
}

func knownUsers(existing []UserID) map[UserID]struct{} {
	known := make(map[UserID]struct{}, len(existing))
	for _, id := range existing {
		known[id] = struct{}{}
	}
	return known
}

func without(ids, removed []UserID) []UserID {
	result := make([]UserID, 0, len(ids))
	for _, id := range ids {
		if !slices.Contains(removed, id) {
			result = append(result, id)
		}
	}
	return result
}

func resolveIDs(rawIDs []string, known map[UserID]struct{}) ([]UserID, bool) {
	var ids []UserID
	invalid := false
	for _, raw := range rawIDs {
		id, ok := canonicalUUID(raw)
		if !ok {
			if raw != "" {
				invalid = true
			}
			continue
		}
		if _, ok := known[id]; ok && !slices.Contains(ids, id) {
			ids = append(ids, id)
		}
	}
	slices.Sort(ids)
	return ids, invalid
}

func canonicalUUID(value string) (UserID, bool) {
	if len(value) != 36 {
		return "", false
	}
	for i, char := range value {
		if i == 8 || i == 13 || i == 18 || i == 23 {
			if char != '-' {
				return "", false
			}
			continue
		}
		if !strings.ContainsRune("0123456789abcdefABCDEF", char) {
			return "", false
		}
	}
	return UserID(strings.ToLower(value)), true
}

func union(groups ...[]UserID) []UserID {
	set := make(map[UserID]struct{})
	for _, group := range groups {
		for _, id := range group {
			set[id] = struct{}{}
		}
	}
	ids := make([]UserID, 0, len(set))
	for id := range set {
		ids = append(ids, id)
	}
	slices.Sort(ids)
	return ids
}

func actions(ids []UserID, grant bool) []UserAction {
	result := make([]UserAction, 0, len(ids))
	for _, id := range ids {
		result = append(result, UserAction{UserID: id, Grant: grant})
	}
	return result
}
