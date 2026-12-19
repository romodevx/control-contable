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
	ID                   string
	ProductID            string
	EntitlementIDs       []string
	Store                string
	Environment          string
	State                PlanState
	GivesAccess          bool
	WillRenew            bool
	ExpiresAt            *time.Time
	GracePeriodExpiresAt *time.Time
	ManagementURL        *string
	ProductChangeID      string
}

// MappingConfig carries validated deployment rules used to map a snapshot.
type MappingConfig struct {
	EntitlementID        string
	ProductPeriods       map[string]string
	AcceptedEnvironments []string
	SandboxCap           time.Duration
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
// retained for display with a nil period, while unaccepted environments fail closed.
func MapSnapshot(snapshot Snapshot, cfg MappingConfig) Plan {
	best := Plan{State: StateNone}
	bestExpiry := time.Time{}
	for _, sub := range snapshot.Subscriptions {
		if !slices.Contains(sub.EntitlementIDs, cfg.EntitlementID) || !accepted(sub.Environment, cfg.AcceptedEnvironments) {
			continue
		}
		if sub.Store != "app_store" && sub.Store != "play_store" {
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
	expiry := *sub.ExpiresAt
	if state == StateGracePeriod && sub.GracePeriodExpiresAt != nil {
		expiry = *sub.GracePeriodExpiresAt
	}
	if strings.EqualFold(sub.Environment, "sandbox") && cfg.SandboxCap > 0 {
		capAt := readAt.Add(cfg.SandboxCap)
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
	if !event.EventAt.IsZero() && event.EventAt.Add(5*time.Minute).Before(stateAt) {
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

// ResolveUsers filters RC identities to known UUIDs. Alias/customer collisions
// revoke all matched users. Explicit transfers are ordered source-first.
func ResolveUsers(input UserSetInput) UserResolution {
	known := make(map[UserID]struct{}, len(input.ExistingUsers))
	for _, id := range input.ExistingUsers {
		known[id] = struct{}{}
	}
	identityIDs, identityInvalid := resolveIDs(append([]string{input.AppUserID, input.OriginalAppUserID}, input.Aliases...), known)
	fromIDs, _ := resolveIDs(input.TransferredFrom, known)
	toIDs, _ := resolveIDs(input.TransferredTo, known)
	all := union(identityIDs, fromIDs, toIDs)
	if len(all) == 0 {
		if identityInvalid {
			return UserResolution{Outcome: OutcomeSkippedAnonymous}
		}
		return UserResolution{Outcome: OutcomeSkippedUnknownUser}
	}
	if len(identityIDs) > 1 && len(fromIDs) == 0 && len(toIDs) == 0 {
		return UserResolution{Outcome: OutcomeConflictMultiUser, UserIDs: all, Actions: actions(all, false)}
	}
	if len(fromIDs) > 0 || len(toIDs) > 0 {
		ordered := union(fromIDs, toIDs)
		acts := make([]UserAction, 0, len(ordered))
		for _, id := range fromIDs {
			acts = append(acts, UserAction{UserID: id})
		}
		for _, id := range toIDs {
			acts = append(acts, UserAction{UserID: id, Grant: true})
		}
		return UserResolution{Outcome: OutcomeProcessed, UserIDs: ordered, Actions: acts}
	}
	return UserResolution{Outcome: OutcomeProcessed, UserIDs: identityIDs, Actions: actions(identityIDs, true)}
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
