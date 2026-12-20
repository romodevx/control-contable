//go:build integration

package subscriptions_test

import (
	"os"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	subscriptionscore "github.com/romodevx/control-contable/backend/cmd/internal/subscriptions"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

func TestMain(m *testing.M) {
	os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up)))
}

// Code review M7-3 MAJOR 4 / security L2: the API and the worker open the cc_webhook
// pool through this one opener, so every statement on it (the per-user advisory lock
// wait included) is bounded at 2 s, and only cc_webhook is accepted.
func TestOpenPool_boundsEveryStatementAndChecksTheRole(t *testing.T) {
	db := pgtest.NewDatabase(t)
	cfg := config.Subscriptions{Enabled: true, DatabaseURL: config.NewSecret(db.URL(t, pgtest.RoleWebhook))}

	pool, err := subscriptionscore.OpenPool(t.Context(), cfg)
	require.NoError(t, err)
	t.Cleanup(func() { _ = pool.Close() })

	var timeout string
	require.NoError(t, pool.QueryRowContext(t.Context(), `SHOW statement_timeout`).Scan(&timeout))
	assert.Equal(t, "2s", timeout)

	_, err = subscriptionscore.OpenPool(t.Context(), config.Subscriptions{
		Enabled: true, DatabaseURL: config.NewSecret(db.URL(t, pgtest.RoleWorker)),
	})
	require.Error(t, err, "another role is refused")

	none, err := subscriptionscore.OpenPool(t.Context(), config.Subscriptions{})
	require.NoError(t, err)
	assert.Nil(t, none, "no pool while the module is not configured")
}
