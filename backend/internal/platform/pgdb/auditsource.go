package pgdb

import (
	"context"
	"fmt"
)

// AuditSource is the source the entitlement audit trigger records
// (entitlements_audit_write reads it from app.audit_source).
type AuditSource string

const (
	// AuditSourceRevenueCat marks pro writes made from a RevenueCat read (ADR-0019).
	AuditSourceRevenueCat AuditSource = "revenuecat"
	// AuditSourceCompCLI marks comp grants and revocations by an operator.
	AuditSourceCompCLI AuditSource = "comp_cli"
)

// setAuditSource is transaction-local (is_local = true), like the user context.
const setAuditSource = "SELECT set_config('app.audit_source', ?, true)"

// SetAuditSource sets the entitlement audit source for the rest of the unit of work
// running in ctx. Repositories cannot send session statements themselves (archtest),
// so this is the one way to name the source; without it the trigger records a pro
// DELETE as an account deletion.
func SetAuditSource(ctx context.Context, source AuditSource) error {
	if source != AuditSourceRevenueCat && source != AuditSourceCompCLI {
		return fmt.Errorf("pgdb: unknown audit source %q", source)
	}
	conn, err := Conn(ctx)
	if err != nil {
		return err
	}
	if err := conn.Exec(setAuditSource, string(source)).Error; err != nil {
		return fmt.Errorf("pgdb: set audit source: %w", err)
	}
	return nil
}
