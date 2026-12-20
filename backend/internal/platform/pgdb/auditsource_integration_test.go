//go:build integration

package pgdb_test

import (
	"context"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

// auditSourceSetting reads app.audit_source in the running unit of work.
func auditSourceSetting(ctx context.Context) (string, error) {
	conn, err := pgdb.Conn(ctx)
	if err != nil {
		return "", err
	}
	var value string
	err = conn.Raw("SELECT coalesce(current_setting('app.audit_source', true), '')").Scan(&value).Error
	return value, err
}

// The entitlement audit trigger reads its source from app.audit_source; SetAuditSource
// sets it for the running transaction only, from an allowlist.
func TestSetAuditSource(t *testing.T) {
	e := newEnv(t, pgtest.RoleApp)
	db := e.db
	db.SetMaxOpenConns(1)

	err := e.txm.ReadWrite(t.Context(), userB, func(ctx context.Context) error {
		require.NoError(t, pgdb.SetAuditSource(ctx, pgdb.AuditSourceRevenueCat))
		got, err := auditSourceSetting(ctx)
		require.NoError(t, err)
		assert.Equal(t, "revenuecat", got)
		return nil
	})
	require.NoError(t, err)

	err = e.txm.ReadWrite(t.Context(), userB, func(ctx context.Context) error {
		got, err := auditSourceSetting(ctx)
		require.NoError(t, err)
		assert.Empty(t, got, "transaction-local: never leaks to the next unit of work on the connection")
		return nil
	})
	require.NoError(t, err)

	require.ErrorIs(t, pgdb.SetAuditSource(t.Context(), pgdb.AuditSourceRevenueCat), pgdb.ErrNoTransaction)
	err = e.txm.ReadWrite(t.Context(), userB, func(ctx context.Context) error {
		return pgdb.SetAuditSource(ctx, pgdb.AuditSource("comp_cli'; --"))
	})
	require.ErrorContains(t, err, "unknown audit source")
}
