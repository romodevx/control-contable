package domain

import (
	"fmt"
	"time"
	_ "time/tzdata"
)

const zoneName = "America/Mexico_City"

var mexicoCity = mustLoadLocation(zoneName)

// AccessLevel is the entitlement level relevant to AI quota rules.
type AccessLevel string

const (
	// AccessTrial is the user's active trial entitlement.
	AccessTrial AccessLevel = "trial"
	// AccessPro is the user's paid entitlement.
	AccessPro AccessLevel = "pro"
	// AccessComp is a complimentary paid entitlement.
	AccessComp AccessLevel = "comp"
	// AccessReadOnly is the user state with no active entitlement.
	AccessReadOnly AccessLevel = "read_only"
)

// Kind identifies one quota counter and the ai_usage ledger operation.
type Kind string

const (
	// KindScan is an AI document extraction.
	KindScan Kind = "extract"
	// KindAdvice is an AI deductibility advice request.
	KindAdvice Kind = "advise"
)

// Outcome is the result stored in the usage ledger.
type Outcome string

const (
	// OutcomeOK records a successful provider response.
	OutcomeOK Outcome = "ok"
	// OutcomeNotReadable means the document could not be parsed into a usable draft.
	OutcomeNotReadable Outcome = "not_readable"
	// OutcomeRefused means the provider refused the request.
	OutcomeRefused Outcome = "refused"
	// OutcomeError means the provider call failed.
	OutcomeError Outcome = "error"
)

// QuotaPolicy contains limits supplied by runtime configuration.
type QuotaPolicy struct {
	TrialScanLimit   int
	TrialAdviceLimit int
	PaidScanLimit    int
	PaidAdviceLimit  int
}

// State is one operation kind's quota as returned to the caller.
type State struct {
	Used            int
	Limit           int
	ResetsAt        *time.Time
	UpgradeRequired bool
}

// Limit returns the configured cap for level and kind. Unknown kinds and
// levels fail closed at zero.
func (p QuotaPolicy) Limit(level AccessLevel, kind Kind) int {
	switch level {
	case AccessTrial:
		if kind == KindScan {
			return p.TrialScanLimit
		}
		if kind == KindAdvice {
			return p.TrialAdviceLimit
		}
	case AccessPro, AccessComp:
		if kind == KindScan {
			return p.PaidScanLimit
		}
		if kind == KindAdvice {
			return p.PaidAdviceLimit
		}
	}
	return 0
}

// Window returns the count window and reset instant for the access level.
// Trial usage is lifetime usage, while paid usage follows Mexico City months.
func (QuotaPolicy) Window(level AccessLevel, now time.Time) (since, resetsAt *time.Time) {
	switch level {
	case AccessTrial:
		return nil, nil
	case AccessPro, AccessComp:
		localNow := now.In(mexicoCity)
		start := time.Date(localNow.Year(), localNow.Month(), 1, 0, 0, 0, 0, mexicoCity)
		end := start.AddDate(0, 1, 0)
		return &start, &end
	default:
		return nil, nil
	}
}

// QuotaState builds the public state for one operation kind.
func (p QuotaPolicy) QuotaState(level AccessLevel, kind Kind, used int, now time.Time) State {
	_, reset := p.Window(level, now)
	return State{Used: used, Limit: p.Limit(level, kind), ResetsAt: reset, UpgradeRequired: level == AccessReadOnly || (level == AccessTrial && used >= p.Limit(level, kind))}
}

func mustLoadLocation(name string) *time.Location {
	loc, err := time.LoadLocation(name)
	if err != nil {
		panic(fmt.Errorf("aiassist domain: load location %q: %w", name, err))
	}
	return loc
}
