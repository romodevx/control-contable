//go:build integration

package migrations_test

import (
	"database/sql"
	"fmt"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

const callAIPurge = "SELECT purge_ai_idempotency_keys($1)"

func TestPurgeAIIdempotencyKeys_DeletesOnlyKeysOlderThan24HoursAcrossUsers(t *testing.T) {
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	owner := db.Connect(t, pgtest.RoleOwner)
	worker := db.Connect(t, pgtest.RoleWorker)
	seedUsers(t, app, userA, userB)

	const (
		oldA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
		newA = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
		oldB = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
	)
	insertKey := func(userID, digest string) {
		t.Helper()
		err := pgtest.AsUser(t.Context(), app, userID, func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), `
INSERT INTO ai_idempotency_keys (user_id, kind, key_hash)
VALUES ($1, 'extract', decode($2, 'hex'))`, userID, digest)
			return err
		})
		require.NoError(t, err)
	}
	insertKey(userA, oldA)
	insertKey(userA, newA)
	insertKey(userB, oldB)

	for _, digest := range []string{oldA, oldB} {
		asOwnerWithoutForce(t, owner, "ai_idempotency_keys", `
UPDATE ai_idempotency_keys SET created_at = now() - interval '25 hours'
WHERE key_hash = decode($1, 'hex')`, digest)
	}

	var purged int
	require.NoError(t, worker.QueryRowContext(t.Context(),
		"SELECT purge_ai_idempotency_keys($1)", purgeBatch).Scan(&purged))
	assert.Equal(t, 2, purged, "old keys belonging to both users are purged")

	for _, tc := range []struct {
		userID string
		want   []string
	}{{userA, []string{newA}}, {userB, nil}} {
		var hashes []string
		err := pgtest.AsUser(t.Context(), app, tc.userID, func(tx *sql.Tx) error {
			rows, err := tx.QueryContext(t.Context(), `
SELECT encode(key_hash, 'hex') FROM ai_idempotency_keys ORDER BY key_hash`)
			if err != nil {
				return err
			}
			defer func() { _ = rows.Close() }()
			for rows.Next() {
				var digest string
				if err := rows.Scan(&digest); err != nil {
					return err
				}
				hashes = append(hashes, digest)
			}
			return rows.Err()
		})
		require.NoError(t, err)
		assert.Equal(t, tc.want, hashes, "user %s", tc.userID)
	}
}

func TestPurgeAIIdempotencyKeys_IsWorkerOnlyAndBounded(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	worker := db.Connect(t, pgtest.RoleWorker)
	for _, role := range []pgtest.Role{pgtest.RoleApp, pgtest.RoleWebhook} {
		_, err := db.Connect(t, role).ExecContext(t.Context(), callAIPurge, 1)
		requireSQLState(t, err, "42501")
	}
	_, err := worker.ExecContext(t.Context(), "DELETE FROM ai_idempotency_keys")
	requireSQLState(t, err, "42501")
	for _, batch := range []any{0, 5001, nil} {
		_, err := worker.ExecContext(t.Context(), callAIPurge, batch)
		requireSQLState(t, err, "22023")
	}

	app := db.Connect(t, pgtest.RoleApp)
	seedUsers(t, app, userA)
	const rows = 3
	for slot := range rows {
		digest := fmt.Sprintf("%064x", slot+1)
		err := pgtest.AsUser(t.Context(), app, userA, func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), `
INSERT INTO ai_idempotency_keys (user_id, kind, key_hash)
VALUES ($1, 'extract', decode($2, 'hex'))`, userA, digest)
			return err
		})
		require.NoError(t, err)
		asOwnerWithoutForce(t, owner, "ai_idempotency_keys", `
UPDATE ai_idempotency_keys SET created_at = now() - interval '25 hours'
WHERE key_hash = decode($1, 'hex')`, digest)
	}

	var purged int
	require.NoError(t, worker.QueryRowContext(t.Context(), callAIPurge, 2).Scan(&purged))
	assert.Equal(t, 2, purged, "LIMIT bounds one call to the requested batch")
	require.NoError(t, worker.QueryRowContext(t.Context(), callAIPurge, 2).Scan(&purged))
	assert.Equal(t, 1, purged, "a second call drains the remaining expired key")
}
