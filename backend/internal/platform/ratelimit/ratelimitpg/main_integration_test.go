//go:build integration

package ratelimitpg_test

import (
	"os"
	"testing"

	"github.com/romodevx/kontla/backend/internal/platform/pgtest"
	"github.com/romodevx/kontla/backend/migrations"
)

func TestMain(m *testing.M) {
	os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up)))
}
