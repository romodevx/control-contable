//go:build integration

package migrations_test

import (
	"database/sql"
	"testing"

	"github.com/pressly/goose/v3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

const (
	legalGroundingFlagVersion = 20261218120000
	previousFlagVersion       = 20261218110000
)

func TestLegalGroundingFlagMigration_DownUp(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	provider, err := migrations.NewProvider(owner)
	require.NoError(t, err)

	_, err = provider.DownTo(t.Context(), previousFlagVersion)
	require.NoError(t, err)
	assert.Equal(t, 0, countLegalGroundingFlags(t, owner), "Down removes both LG flags")
	assert.Equal(t, 0, countLegalGroundingPresetFlags(t, owner), "Down leaves no LG preset memberships")

	_, err = provider.Up(t.Context())
	require.NoError(t, err)
	assert.Equal(t, goose.StateApplied, migrationState(t, provider, legalGroundingFlagVersion))
	assert.Equal(t, 2, countLegalGroundingFlags(t, owner))
	assert.Equal(t, 0, countLegalGroundingPresetFlags(t, owner), "LG flags are absent from every preset")
	assert.Equal(t, 0, countEnabledLegalGroundingFlags(t, owner), "both LG flags restore OFF")
}

func countLegalGroundingFlags(t *testing.T, owner *sql.DB) int {
	t.Helper()
	var count int
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT count(*) FROM feature_flags
WHERE key IN ('module_activity', 'module_legalgrounding')`).Scan(&count))
	return count
}

func countEnabledLegalGroundingFlags(t *testing.T, owner *sql.DB) int {
	t.Helper()
	var count int
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT count(*) FROM feature_flags
WHERE key IN ('module_activity', 'module_legalgrounding') AND enabled`).Scan(&count))
	return count
}

func countLegalGroundingPresetFlags(t *testing.T, owner *sql.DB) int {
	t.Helper()
	var count int
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT count(*) FROM flag_preset_flags
WHERE flag_key IN ('module_activity', 'module_legalgrounding')`).Scan(&count))
	return count
}
