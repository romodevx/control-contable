package usecase

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"slices"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

const (
	// InlineBudget bounds the processing the webhook request waits for (ADR-0019 D2).
	InlineBudget = 10 * time.Second
	// maxEventID is the revenuecat_events.event_id bound.
	maxEventID = 128
	// maxProjectionBytes stays under the inbox CHECK (pg_column_size <= 16384).
	maxProjectionBytes = 12 << 10
	// firstRetry and maxRetry bound the backoff of failed processing (ADR-0019 D2 a).
	firstRetry = time.Minute
	maxRetry   = time.Hour
	// GiveUpAfter is when a failing event leaves the backlog with an alert.
	GiveUpAfter = 48 * time.Hour
)

var (
	// ErrInvalidEvent is a webhook body we cannot store (D6: 400).
	ErrInvalidEvent = errors.New("subscriptions: invalid revenuecat event")
	// ErrInboxUnavailable means the event could not be stored (D6: 503, RC retries).
	ErrInboxUnavailable = errors.New("subscriptions: event inbox unavailable")
)

// EventInput is the subset of a RevenueCat webhook event we rely on, already
// decoded by the HTTP adapter. Its fields are exactly the D4 projection allowlist.
type EventInput struct {
	ID                        string   `json:"id"`
	Type                      string   `json:"type"`
	Environment               string   `json:"environment"`
	AppUserID                 string   `json:"app_user_id"`
	OriginalAppUserID         string   `json:"original_app_user_id,omitempty"`
	Aliases                   []string `json:"aliases,omitempty"`
	TransferredFrom           []string `json:"transferred_from,omitempty"`
	TransferredTo             []string `json:"transferred_to,omitempty"`
	EventTimestampMs          int64    `json:"event_timestamp_ms"`
	ExpirationAtMs            *int64   `json:"expiration_at_ms,omitempty"`
	PurchasedAtMs             *int64   `json:"purchased_at_ms,omitempty"`
	GracePeriodExpirationAtMs *int64   `json:"grace_period_expiration_at_ms,omitempty"`
	ProductID                 *string  `json:"product_id,omitempty"`
	EntitlementIDs            []string `json:"entitlement_ids,omitempty"`
	Store                     *string  `json:"store,omitempty"`
	PeriodType                *string  `json:"period_type,omitempty"`
	CancelReason              *string  `json:"cancel_reason,omitempty"`
	ExpirationReason          *string  `json:"expiration_reason,omitempty"`
}

// InboxRecord is one revenuecat_events row as inserted.
type InboxRecord struct {
	EventID     string
	Type        string
	Environment string
	AppUserID   string
	EventAt     time.Time
	// Projection is the JSON of EventInput: the allowlisted keys only, never the raw body.
	Projection []byte
	BodySHA256 [32]byte
	ReceivedAt time.Time
	// NextAttemptAt puts the row in the backlog until processing finishes, so a crash
	// between insert and outcome is repaired by the reconcile job.
	NextAttemptAt time.Time
}

// InboxRow is a stored event with its processing state.
type InboxRow struct {
	InboxRecord
	Attempts  int
	Outcome   domain.EventOutcome
	UserIDs   []domain.UserID
	Processed bool
}

// Inbox is revenuecat_events on the cc_webhook pool; every method runs inside a
// System unit of work (a service-only table, no user context).
type Inbox interface {
	// Insert stores rec unless its event id exists; it reports whether it inserted.
	Insert(ctx context.Context, rec InboxRecord) (bool, error)
	// Finish records the final outcome and takes the row out of the backlog.
	Finish(ctx context.Context, eventID string, outcome domain.EventOutcome, users []domain.UserID) error
	// Retry records a failed attempt and when to try again.
	Retry(ctx context.Context, eventID string, attempts int, next time.Time, users []domain.UserID) error
	// Due returns unprocessed rows whose next attempt is due, oldest first.
	Due(ctx context.Context, now time.Time, limit int) ([]InboxRow, error)
	// OldestPending returns the received_at of the oldest unprocessed row; found is
	// false when the backlog is empty.
	OldestPending(ctx context.Context) (receivedAt time.Time, found bool, err error)
}

// IngestDeps are the Ingestor's ports.
type IngestDeps struct {
	Syncer               *Syncer
	Units                tx.Manager
	System               tx.SystemManager
	State                StateStore
	Inbox                Inbox
	AcceptedEnvironments []string
	Now                  func() time.Time
	// Jitter returns a value in [0, 1).
	Jitter func() float64
	Logger *slog.Logger
}

// Ingestor stores RevenueCat webhook events and turns each into pulls (ADR-0019 D2).
type Ingestor struct {
	syncer   *Syncer
	units    tx.Manager
	system   tx.SystemManager
	state    StateStore
	inbox    Inbox
	accepted []string
	now      func() time.Time
	jitter   func() float64
	logger   *slog.Logger
}

// NewIngestor checks the ports.
func NewIngestor(d IngestDeps) (*Ingestor, error) {
	if d.Syncer == nil || d.Units == nil || d.System == nil || d.State == nil ||
		d.Inbox == nil || d.Now == nil || d.Jitter == nil || len(d.AcceptedEnvironments) == 0 {
		return nil, errors.New("subscriptions: ingestor needs a syncer, units of work, store, inbox, clock, jitter and environments")
	}
	if d.Logger == nil {
		d.Logger = slog.New(slog.DiscardHandler)
	}
	return &Ingestor{
		syncer: d.Syncer, units: d.Units, system: d.System, state: d.State,
		inbox: d.Inbox, accepted: d.AcceptedEnvironments, now: d.Now, jitter: d.Jitter,
		logger: d.Logger,
	}, nil
}

// IngestResult is what the webhook answer reports.
type IngestResult struct {
	// Duplicate is a known event id: a 200 no-op.
	Duplicate bool
	// Stored means this request inserted the event and processed it inline.
	Stored  bool
	Outcome domain.EventOutcome
}

// IngestEvent validates in, stores its allowlisted projection with the digest of the
// verified raw body, and processes it inline within InlineBudget. Once stored the
// event is durable: a failed pull is retried by the reconcile job, never by RC (D6).
func (i *Ingestor) IngestEvent(ctx context.Context, in EventInput, bodySHA256 [32]byte) (IngestResult, error) {
	rec, err := i.record(in, bodySHA256)
	if err != nil {
		return IngestResult{}, err
	}
	var inserted bool
	err = i.system.System(ctx, func(ctx context.Context) error {
		var err error
		inserted, err = i.inbox.Insert(ctx, rec)
		return err
	})
	if errors.Is(err, ErrInvalidEvent) {
		return IngestResult{}, err
	}
	if err != nil {
		return IngestResult{}, fmt.Errorf("%w: %w", ErrInboxUnavailable, err)
	}
	if !inserted {
		return IngestResult{Duplicate: true}, nil
	}
	// The request may end now; the stored event's processing must not.
	work, cancel := context.WithTimeout(context.WithoutCancel(ctx), InlineBudget)
	defer cancel()
	row := InboxRow{InboxRecord: rec}
	outcome, _ := i.process(work, row, domain.PurposeWebhook, nil)
	return IngestResult{Stored: true, Outcome: outcome}, nil
}

func (i *Ingestor) record(in EventInput, bodySHA256 [32]byte) (InboxRecord, error) {
	subject := subjectOf(in)
	switch {
	case in.ID == "" || len(in.ID) > maxEventID:
		return InboxRecord{}, fmt.Errorf("%w: event id", ErrInvalidEvent)
	case in.Type == "":
		return InboxRecord{}, fmt.Errorf("%w: type", ErrInvalidEvent)
	case subject == "":
		return InboxRecord{}, fmt.Errorf("%w: app_user_id, or transferred_to on a TRANSFER", ErrInvalidEvent)
	case in.EventTimestampMs <= 0:
		return InboxRecord{}, fmt.Errorf("%w: event_timestamp_ms", ErrInvalidEvent)
	case in.Environment != "SANDBOX" && in.Environment != "PRODUCTION":
		return InboxRecord{}, fmt.Errorf("%w: environment", ErrInvalidEvent)
	}
	projection, err := json.Marshal(in)
	if err != nil {
		return InboxRecord{}, fmt.Errorf("%w: %w", ErrInvalidEvent, err)
	}
	if len(projection) > maxProjectionBytes {
		return InboxRecord{}, fmt.Errorf("%w: projection over %d bytes", ErrInvalidEvent, maxProjectionBytes)
	}
	now := i.now()
	return InboxRecord{
		EventID: in.ID, Type: in.Type, Environment: in.Environment, AppUserID: subject,
		EventAt: time.UnixMilli(in.EventTimestampMs).UTC(), Projection: projection, BodySHA256: bodySHA256,
		ReceivedAt: now, NextAttemptAt: now.Add(firstRetry),
	}, nil
}

// transferType is the RevenueCat event that moves a purchase between app user ids.
const transferType = "TRANSFER"

// The ingestion metric lines (M7-4.5).
const (
	eventOutcome  = "subscription_event_outcome"
	eventTransfer = "subscription_transfer"
	// subscriptionHashPrefix separates a store subscription id's keyed hash from a
	// user id's under the same key.
	subscriptionHashPrefix = "subscription:"
)

// metricTypes are RevenueCat's webhook event types: the closed set a log line may
// name, so a crafted type cannot inflate a metric label's cardinality (security
// review M7-4 I5).
var metricTypes = map[string]bool{
	"TEST": true, "INITIAL_PURCHASE": true, "RENEWAL": true, "CANCELLATION": true, "UNCANCELLATION": true,
	"NON_RENEWING_PURCHASE": true, "SUBSCRIPTION_PAUSED": true, "EXPIRATION": true, "BILLING_ISSUE": true,
	"PRODUCT_CHANGE": true, "TRANSFER": true, "SUBSCRIPTION_EXTENDED": true, "TEMPORARY_ENTITLEMENT_GRANT": true,
	"REFUND_REVERSED": true, "INVOICE_ISSUANCE": true, "VIRTUAL_CURRENCY_TRANSACTION": true, "EXPERIMENT_ENROLLMENT": true,
}

// metricType is typ when RevenueCat documents it, otherwise "other".
func metricType(typ string) string {
	if metricTypes[typ] {
		return typ
	}
	return "other"
}

// subjectOf is the id the inbox row is filed under: app_user_id, or on a TRANSFER
// (which RevenueCat sends without one) the first destination.
func subjectOf(in EventInput) string {
	if id := strings.TrimSpace(in.AppUserID); id != "" {
		return id
	}
	if in.Type == transferType && len(in.TransferredTo) > 0 {
		return strings.TrimSpace(in.TransferredTo[0])
	}
	return ""
}

// DueReport counts one backlog run.
type DueReport struct {
	Attempted int
	Processed int
	Failed    int
	GaveUp    int
}

// ProcessDue retries the inbox backlog (ADR-0019 D2 a) page by page until no due
// event is left, pulling each user once per call however many of their events are
// due, across pages (D3). It is bounded by ctx (the caller's time share) and the
// shared read budget, not by a count: it stops, returning domain.ErrReadBudgetSpent
// or ctx's error, at the first read refused by the budget or cut by ctx; that event
// and every later one stay due and the next run resumes. pageSize bounds one read of
// the inbox. Every settled event leaves the due set (finished, or retried no sooner
// than the first backoff), so each page is new work; an event seen earlier in the
// call (its retry already due again) ends the call rather than looping.
func (i *Ingestor) ProcessDue(ctx context.Context, purpose domain.ReadPurpose, pageSize int) (DueReport, error) {
	var report DueReport
	pulls := pullMemo{}
	seen := map[string]bool{}
	for {
		due, err := i.duePage(ctx, pageSize)
		if err != nil {
			return report, err
		}
		fresh := 0
		for _, row := range due {
			if seen[row.EventID] {
				continue
			}
			seen[row.EventID] = true
			fresh++
			if err := i.processDueRow(ctx, row, purpose, pulls, &report); err != nil {
				return report, err
			}
		}
		if len(due) < pageSize || fresh == 0 {
			return report, nil
		}
	}
}

func (i *Ingestor) duePage(ctx context.Context, pageSize int) ([]InboxRow, error) {
	var due []InboxRow
	err := i.system.System(ctx, func(ctx context.Context) error {
		var err error
		due, err = i.inbox.Due(ctx, i.now(), pageSize)
		return err
	})
	if err != nil {
		return nil, fmt.Errorf("subscriptions: inbox backlog: %w", err)
	}
	return due, nil
}

// processDueRow settles one due event into report; an error ends the call.
func (i *Ingestor) processDueRow(ctx context.Context, row InboxRow, purpose domain.ReadPurpose, pulls pullMemo, report *DueReport) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	report.Attempted++
	if i.now().Sub(row.ReceivedAt) >= GiveUpAfter {
		if err := i.giveUp(ctx, row); err != nil {
			return err
		}
		report.GaveUp++
		return nil
	}
	outcome, err := i.process(ctx, row, purpose, pulls)
	if errors.Is(err, domain.ErrReadBudgetSpent) || ctx.Err() != nil {
		return errors.Join(err, ctx.Err())
	}
	if outcome == domain.OutcomeFailedUpstream {
		report.Failed++
		return nil
	}
	report.Processed++
	return nil
}

// BacklogAge is how long the oldest unprocessed event has waited (zero when the
// backlog is empty): the backlog age metric (M7-4.5).
func (i *Ingestor) BacklogAge(ctx context.Context) (time.Duration, error) {
	var oldest time.Time
	var found bool
	err := i.system.System(ctx, func(ctx context.Context) error {
		var err error
		oldest, found, err = i.inbox.OldestPending(ctx)
		return err
	})
	if err != nil || !found {
		return 0, err
	}
	return max(i.now().Sub(oldest), 0), nil
}

// process decides and applies one stored event. A spent budget share on the backlog
// path leaves the row untouched and is returned; every other failure is recorded as
// a retry.
// pullMemo is one backlog run's pulls by user: a user pulled for one event is not
// pulled again for the next (nil on the inline path).
type pullMemo map[domain.UserID]error

func (i *Ingestor) process(ctx context.Context, row InboxRow, purpose domain.ReadPurpose, pulls pullMemo) (domain.EventOutcome, error) {
	outcome, err := i.apply(ctx, row, purpose, pulls)
	// The events-by-type-and-outcome metric (M7-4.5); a retry is failed_upstream.
	i.logger.InfoContext(ctx, eventOutcome, slog.String("event", eventOutcome), slog.String("type", metricType(row.Type)),
		slog.String("outcome", string(outcome)))
	return outcome, err
}

func (i *Ingestor) apply(ctx context.Context, row InboxRow, purpose domain.ReadPurpose, pulls pullMemo) (domain.EventOutcome, error) {
	var in EventInput
	if err := json.Unmarshal(row.Projection, &in); err != nil {
		return i.retry(ctx, row, nil, fmt.Errorf("decode projection: %w", err))
	}
	event := domain.Event{Type: row.Type, Environment: row.Environment, EventAt: row.EventAt}
	if outcome := domain.EventOutcomeFor(event, i.accepted, time.Time{}); outcome != domain.OutcomeProcessed {
		return i.finish(ctx, row.EventID, outcome, nil)
	}
	resolution, err := i.resolve(ctx, in)
	if err != nil {
		return i.retry(ctx, row, nil, err)
	}
	switch resolution.Outcome {
	case domain.OutcomeProcessed:
		return i.pullEach(ctx, row, event, resolution, purpose, pulls)
	case domain.OutcomeConflictMultiUser:
		i.syncer.logConflict(ctx, "event", resolution.Actions)
		return i.revokeEach(ctx, row, resolution, purpose)
	default:
		return i.finish(ctx, row.EventID, resolution.Outcome, nil)
	}
}

func (i *Ingestor) resolve(ctx context.Context, in EventInput) (domain.UserResolution, error) {
	raw := slices.Concat([]string{in.AppUserID, in.OriginalAppUserID}, in.Aliases, in.TransferredFrom, in.TransferredTo)
	existing, err := i.syncer.existingUsers(ctx, identityIDs(raw[0], raw[1:]))
	if err != nil {
		return domain.UserResolution{}, err
	}
	return domain.ResolveUsers(domain.UserSetInput{
		AppUserID: in.AppUserID, OriginalAppUserID: in.OriginalAppUserID, Aliases: in.Aliases,
		TransferredFrom: in.TransferredFrom, TransferredTo: in.TransferredTo, ExistingUsers: existing,
	}), nil
}

// pullEach pulls every resolved user in action order (transfer sources first),
// skipping a user whose stored read already includes the event.
func (i *Ingestor) pullEach(ctx context.Context, row InboxRow, event domain.Event, res domain.UserResolution, purpose domain.ReadPurpose, pulls pullMemo) (domain.EventOutcome, error) {
	pulled := false
	for _, action := range res.Actions {
		if err, done := pulls[action.UserID]; done {
			if err != nil {
				return i.retry(ctx, row, res.UserIDs, err)
			}
			pulled = true
			continue
		}
		superseded, err := i.superseded(ctx, action.UserID, event)
		if err != nil {
			return i.retry(ctx, row, res.UserIDs, err)
		}
		if superseded {
			continue
		}
		result, err := i.syncer.SyncUser(ctx, action.UserID, purpose)
		if err == nil && row.Type == transferType && action.Grant {
			i.logTransfer(ctx, result)
		}
		if err != nil && !yields(ctx, purpose, err) && pulls != nil {
			pulls[action.UserID] = err
		}
		if err != nil {
			return i.retryOrYield(ctx, row, res.UserIDs, purpose, err)
		}
		if pulls != nil {
			pulls[action.UserID] = nil
		}
		pulled = true
	}
	if !pulled {
		return i.finish(ctx, row.EventID, domain.OutcomeSuperseded, res.UserIDs)
	}
	return i.finish(ctx, row.EventID, domain.OutcomeProcessed, res.UserIDs)
}

// revokeEach pulls every user of an event-level conflict with grants suppressed.
func (i *Ingestor) revokeEach(ctx context.Context, row InboxRow, res domain.UserResolution, purpose domain.ReadPurpose) (domain.EventOutcome, error) {
	for _, action := range res.Actions {
		if _, err := i.syncer.sync(ctx, action.UserID, purpose, syncOptions{noGrant: true}); err != nil {
			return i.retryOrYield(ctx, row, res.UserIDs, purpose, err)
		}
	}
	return i.finish(ctx, row.EventID, domain.OutcomeConflictMultiUser, res.UserIDs)
}

func (i *Ingestor) superseded(ctx context.Context, user domain.UserID, event domain.Event) (bool, error) {
	var stateAt time.Time
	var found bool
	err := i.units.ReadOnly(ctx, string(user), func(ctx context.Context) error {
		var err error
		stateAt, found, err = i.state.StateAt(ctx, user)
		return err
	})
	if err != nil || !found {
		return false, err
	}
	return domain.EventOutcomeFor(event, i.accepted, stateAt) == domain.OutcomeSuperseded, nil
}

// retryOrYield: on the backlog path a spent budget or a cut run leaves the row for
// the next run without counting an attempt; inline, it is an ordinary retry.
func (i *Ingestor) retryOrYield(ctx context.Context, row InboxRow, users []domain.UserID, purpose domain.ReadPurpose, err error) (domain.EventOutcome, error) {
	if yields(ctx, purpose, err) {
		return domain.OutcomeFailedUpstream, errors.Join(err, ctx.Err())
	}
	return i.retry(ctx, row, users, err)
}

// yields reports a backlog read that must not count as a failed attempt.
func yields(ctx context.Context, purpose domain.ReadPurpose, err error) bool {
	return purpose != domain.PurposeWebhook && (errors.Is(err, domain.ErrReadBudgetSpent) || ctx.Err() != nil)
}

func (i *Ingestor) retry(ctx context.Context, row InboxRow, users []domain.UserID, cause error) (domain.EventOutcome, error) {
	attempts := row.Attempts + 1
	next := i.now().Add(backoff(attempts, i.jitter()))
	i.logger.WarnContext(ctx, "subscription_event_retry", slog.Int("attempts", attempts), slog.String("type", metricType(row.Type)),
		slog.String("cause", errorClass(cause)))
	// The stored row must record the attempt even when the inline budget ran out.
	store, cancel := context.WithTimeout(context.WithoutCancel(ctx), InlineBudget)
	defer cancel()
	err := i.system.System(store, func(ctx context.Context) error {
		return i.inbox.Retry(ctx, row.EventID, attempts, next, users)
	})
	if err != nil {
		return domain.OutcomeFailedUpstream, fmt.Errorf("subscriptions: record retry: %w", err)
	}
	return domain.OutcomeFailedUpstream, nil
}

func (i *Ingestor) finish(ctx context.Context, eventID string, outcome domain.EventOutcome, users []domain.UserID) (domain.EventOutcome, error) {
	err := i.system.System(ctx, func(ctx context.Context) error {
		return i.inbox.Finish(ctx, eventID, outcome, users)
	})
	if err != nil {
		return domain.OutcomeFailedUpstream, fmt.Errorf("subscriptions: record outcome: %w", err)
	}
	return outcome, nil
}

// logTransfer counts a transfer that gave the destination pro, per store
// subscription (keyed hash, never the store id): repeated transfers of one
// subscription alert (M7-4.5).
func (i *Ingestor) logTransfer(ctx context.Context, result SyncResult) {
	if !result.Plan.GrantsPro || result.Plan.SubscriptionID == "" {
		return
	}
	i.logger.InfoContext(ctx, eventTransfer, slog.String("event", eventTransfer),
		slog.String("subscription_hash", i.syncer.hasher.Hash(domain.UserID(subscriptionHashPrefix+result.Plan.SubscriptionID))))
}

func (i *Ingestor) giveUp(ctx context.Context, row InboxRow) error {
	i.logger.ErrorContext(ctx, "subscription_event_gave_up", alertEvent("subscription_event_gave_up"), slog.Int("attempts", row.Attempts), slog.String("type", metricType(row.Type)))
	_, err := i.finish(ctx, row.EventID, domain.OutcomeFailedUpstream, row.UserIDs)
	return err
}

// backoff is the delay after the attempts-th failure: 1 min doubling to 1 h, with
// equal jitter (half fixed, half random) so a burst does not retry in lockstep.
func backoff(attempts int, jitter float64) time.Duration {
	exp := math.Min(float64(attempts-1), 6)
	delay := min(time.Duration(float64(firstRetry)*math.Pow(2, exp)), maxRetry)
	if attempts > 1 {
		half := delay / 2
		delay = half + time.Duration(float64(half)*jitter)
	}
	return delay
}

// errorClass names a failure for logs without its text (which may quote ids).
func errorClass(err error) string {
	switch {
	case errors.Is(err, domain.ErrReadBudgetSpent):
		return "budget_spent"
	case errors.Is(err, ErrUpstream):
		return "upstream"
	case errors.Is(err, ErrHolderConflict):
		return "holder_conflict"
	case errors.Is(err, context.DeadlineExceeded), errors.Is(err, context.Canceled):
		return "deadline"
	default:
		return "database"
	}
}
