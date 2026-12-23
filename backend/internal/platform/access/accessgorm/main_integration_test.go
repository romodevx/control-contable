//go:build integration

package accessgorm_test

import (
	"os"
	"testing"

	"github.com/romodevx/cuentla/backend/internal/platform/pgtest"
	"github.com/romodevx/cuentla/backend/migrations"
)

func TestMain(m *testing.M) {
	os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up)))
}
