//go:build integration

package jobstore_test

import (
	"database/sql"
	"os"
	"testing"

	"github.com/romodevx/kontla/backend/internal/platform/pgtest"
	"github.com/romodevx/kontla/backend/migrations"
)

func TestMain(m *testing.M) {
	os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up)))
}

// databases is one test's fresh migrated database, as kt_app (fixtures) and
// kt_worker (the job).
func databases(t *testing.T) (app, worker *sql.DB) {
	t.Helper()
	db := pgtest.NewDatabase(t)
	return db.Connect(t, pgtest.RoleApp), db.Connect(t, pgtest.RoleWorker)
}
