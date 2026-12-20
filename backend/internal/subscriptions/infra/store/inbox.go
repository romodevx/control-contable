package store

import (
	"context"
	"fmt"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

// Inbox implements usecase.Inbox on revenuecat_events (cc_webhook, System unit of work).
type Inbox struct{}

var _ usecase.Inbox = Inbox{}

// NewInbox returns the inbox.
func NewInbox() Inbox { return Inbox{} }

const insertEventSQL = `
INSERT INTO revenuecat_events (event_id, type, environment, app_user_id, event_at, projection, body_sha256,
  received_at, next_attempt_at)
VALUES (?, ?, ?, ?, ?, CAST(? AS jsonb), ?, ?, ?)
ON CONFLICT (event_id) DO NOTHING
RETURNING event_id`

// Insert implements usecase.Inbox.
func (Inbox) Insert(ctx context.Context, rec usecase.InboxRecord) (bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return false, err
	}
	var inserted []string
	err = db.Raw(insertEventSQL, rec.EventID, rec.Type, rec.Environment, rec.AppUserID, rec.EventAt,
		string(rec.Projection), bytea(rec.BodySHA256[:]), rec.ReceivedAt, rec.NextAttemptAt).Scan(&inserted).Error
	if isCheckViolation(err) {
		// A row the inbox's CHECKs refuse can never be stored: 400, so RC stops retrying.
		return false, fmt.Errorf("%w: inbox refused the row: %w", usecase.ErrInvalidEvent, err)
	}
	if err != nil {
		return false, fmt.Errorf("subscriptions store: insert event: %w", err)
	}
	return len(inserted) == 1, nil
}

// Finish implements usecase.Inbox.
func (Inbox) Finish(ctx context.Context, eventID string, outcome domain.EventOutcome, users []domain.UserID) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	err = db.Exec(`UPDATE revenuecat_events SET outcome = ?, user_ids = CAST(? AS uuid[]), processed_at = now(),
  next_attempt_at = NULL WHERE event_id = ?`, string(outcome), uuidArray(users), eventID).Error
	if err != nil {
		return fmt.Errorf("subscriptions store: finish event: %w", err)
	}
	return nil
}

// Retry implements usecase.Inbox.
func (Inbox) Retry(ctx context.Context, eventID string, attempts int, next time.Time, users []domain.UserID) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	err = db.Exec(`UPDATE revenuecat_events SET outcome = 'failed_upstream', attempts = LEAST(?, 32767),
  next_attempt_at = ?, user_ids = CAST(? AS uuid[]) WHERE event_id = ? AND processed_at IS NULL`,
		attempts, next, uuidArray(users), eventID).Error
	if err != nil {
		return fmt.Errorf("subscriptions store: retry event: %w", err)
	}
	return nil
}

// dueRow is one backlog row as scanned.
type dueRow struct {
	EventID     string
	Type        string
	Environment string
	AppUserID   string
	EventAt     time.Time
	Projection  string
	ReceivedAt  time.Time
	Attempts    int
	UserIDs     string
}

// OldestPending implements usecase.Inbox: the backlog partial index holds exactly
// the unprocessed rows.
func (Inbox) OldestPending(ctx context.Context) (time.Time, bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return time.Time{}, false, err
	}
	var oldest []time.Time
	err = db.Raw(`SELECT min(received_at) FROM revenuecat_events WHERE processed_at IS NULL HAVING count(*) > 0`).
		Scan(&oldest).Error
	if err != nil {
		return time.Time{}, false, fmt.Errorf("subscriptions store: oldest pending event: %w", err)
	}
	if len(oldest) == 0 {
		return time.Time{}, false, nil
	}
	return oldest[0], true, nil
}

// Due implements usecase.Inbox. The backlog index (next_attempt_at WHERE processed_at
// IS NULL) serves the range and the order.
func (Inbox) Due(ctx context.Context, now time.Time, limit int) ([]usecase.InboxRow, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return nil, err
	}
	var rows []dueRow
	err = db.Raw(`SELECT event_id, type, environment, app_user_id, event_at, projection::text AS projection,
  received_at, attempts, array_to_string(user_ids, ',') AS user_ids
FROM revenuecat_events
WHERE processed_at IS NULL AND next_attempt_at <= ?
ORDER BY next_attempt_at, event_id
LIMIT ?`, now, limit).Scan(&rows).Error
	if err != nil {
		return nil, fmt.Errorf("subscriptions store: due events: %w", err)
	}
	out := make([]usecase.InboxRow, len(rows))
	for i, r := range rows {
		out[i] = usecase.InboxRow{
			InboxRecord: usecase.InboxRecord{
				EventID: r.EventID, Type: r.Type, Environment: r.Environment, AppUserID: r.AppUserID,
				EventAt: r.EventAt, Projection: []byte(r.Projection), ReceivedAt: r.ReceivedAt,
			},
			Attempts: r.Attempts, UserIDs: splitUsers(r.UserIDs),
		}
	}
	return out, nil
}

func splitUsers(joined string) []domain.UserID {
	if joined == "" {
		return nil
	}
	parts := strings.Split(joined, ",")
	users := make([]domain.UserID, len(parts))
	for i, part := range parts {
		users[i] = domain.UserID(part)
	}
	return users
}
