package store

import (
	"context"
	"errors"
	"fmt"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

const (
	// purgeInboxSQL deletes the user's inbox rows and pseudonymizes, with the keyed
	// user hash, the rows that also name someone else (security review M7-1 F2).
	purgeInboxSQL = "SELECT purge_revenuecat_events_for_user(?::uuid, ?)"
	// redactAuditSQL replaces the user's audit reasons with "redacted"; the rows stay.
	redactAuditSQL = "SELECT redact_entitlement_audit_for_user(?::uuid)"
)

// AccountPurge erases a deleted account's subscription data that no foreign key
// cascades (M7-4.6): the RevenueCat inbox rows and the entitlement audit reasons. It
// runs as cc_app inside deleteMe's own transaction, after the users row is gone (the
// pro / comp cascade has written its account_deletion audit rows by then); both
// definers refuse any user but app.current_user_id.
type AccountPurge struct {
	hasher usecase.UserHasher
}

// NewAccountPurge returns the purge keyed by hasher, the same keyed user hash every
// subscriptions log line carries, so pseudonymized evidence still matches the logs.
func NewAccountPurge(hasher usecase.UserHasher) (AccountPurge, error) {
	if hasher == nil {
		return AccountPurge{}, errors.New("subscriptions store: the account purge needs the user hasher")
	}
	return AccountPurge{hasher: hasher}, nil
}

// PurgeUser runs both definers for user in the caller's transaction.
func (p AccountPurge) PurgeUser(ctx context.Context, user domain.UserID) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	if err := db.Exec(purgeInboxSQL, string(user), p.hasher.Hash(user)).Error; err != nil {
		return fmt.Errorf("subscriptions store: purge inbox: %w", err)
	}
	if err := db.Exec(redactAuditSQL, string(user)).Error; err != nil {
		return fmt.Errorf("subscriptions store: redact audit: %w", err)
	}
	return nil
}
