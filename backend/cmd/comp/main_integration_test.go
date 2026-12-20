//go:build integration

package main

import (
	"bytes"
	"database/sql"
	"errors"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/userhash"
	"github.com/romodevx/control-contable/backend/migrations"
)

func TestMain(m *testing.M) {
	os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up)))
}

const otherUser = "0199d4a2-0000-7000-8000-00000000c0b2"

// insertUserSQL registers user $1 as cc_app does at sign-up, with opaque values
// derived from the id.
const insertUserSQL = `
INSERT INTO users (id, email_hash, email_encrypted, email_key_id, password_hash, name)
VALUES ($1::text::uuid, sha256(convert_to($1::text, 'UTF8')),
        '\x0001'::bytea || sha256(convert_to($1::text, 'UTF8')) || sha256(convert_to($1::text, 'UTF8')),
        1, '$' || 'argon2id$v=19$m=1,t=1,p=1$' || md5($1::text) || '$' || md5($1::text || '/k'), 'Ana')`

type compEnv struct {
	db    *pgtest.Database
	owner *sql.DB
	out   *bytes.Buffer
	logs  *bytes.Buffer
}

func newCompEnv(t *testing.T) compEnv {
	t.Helper()
	db := pgtest.NewDatabase(t)
	e := compEnv{db: db, owner: db.Connect(t, pgtest.RoleOwner), out: &bytes.Buffer{}, logs: &bytes.Buffer{}}
	app := db.Connect(t, pgtest.RoleApp)
	for _, id := range []string{compUser, otherUser} {
		require.NoError(t, pgtest.AsUser(t.Context(), app, id, func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), insertUserSQL, id)
			return err
		}))
	}
	return e
}

// comp runs the CLI as the local operator login against this database.
func (e compEnv) comp(t *testing.T, args ...string) error {
	t.Helper()
	env := map[string]string{"APP_ENV": "dev", "COMP_DATABASE_URL": e.db.URL(t, pgtest.RoleCompOperator)}
	lookup := func(name string) (string, bool) { v, ok := env[name]; return v, ok }
	return run(t.Context(), args, lookup, e.out, e.logs)
}

type auditRow struct {
	action, operator, source, reason string
	until                            *time.Time
}

// audit is the user's comp audit trail, oldest first, read as cc_comp_admin.
func (e compEnv) audit(t *testing.T, user string) []auditRow {
	t.Helper()
	tx, err := e.owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback() }()
	_, err = tx.ExecContext(t.Context(), `SET LOCAL ROLE cc_comp_admin`)
	require.NoError(t, err)
	rows, err := tx.QueryContext(t.Context(), `SELECT action, operator, source, coalesce(reason, ''), until
FROM entitlement_audit WHERE kind = 'comp' AND user_id = $1::uuid ORDER BY at, id`, user)
	require.NoError(t, err)
	defer func() { _ = rows.Close() }()
	var out []auditRow
	for rows.Next() {
		var r auditRow
		require.NoError(t, rows.Scan(&r.action, &r.operator, &r.source, &r.reason, &r.until))
		out = append(out, r)
	}
	require.NoError(t, rows.Err())
	return out
}

// compEndsAt reads the user's comp row as the owner would see it through the comp
// policy; found is false when there is none.
func (e compEnv) compEndsAt(t *testing.T, user string) (ends *time.Time, found bool) {
	t.Helper()
	tx, err := e.owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback() }()
	_, err = tx.ExecContext(t.Context(), `SET LOCAL ROLE cc_comp_admin`)
	require.NoError(t, err)
	_, err = tx.ExecContext(t.Context(), `SELECT set_config('app.current_user_id', $1, true)`, user)
	require.NoError(t, err)
	err = tx.QueryRowContext(t.Context(), `SELECT ends_at FROM entitlements WHERE user_id = $1::uuid AND kind = 'comp'`, user).Scan(&ends)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, false
	}
	require.NoError(t, err)
	return ends, true
}

func TestComp_DryRunWritesNothing(t *testing.T) {
	e := newCompEnv(t)

	require.NoError(t, e.comp(t, "grant", "-user", compUser, "-until", "2027-01-31", "-reason", reason))

	_, found := e.compEndsAt(t, compUser)
	assert.False(t, found)
	assert.Empty(t, e.audit(t, compUser))
	assert.Contains(t, e.out.String(), "dry run")
	assert.Contains(t, e.out.String(), "-apply")
}

func TestComp_GrantUpdateRevokeLeaveTheAuditTrail(t *testing.T) {
	e := newCompEnv(t)
	until := time.Now().UTC().AddDate(0, 1, 0)
	day := until.Format(time.DateOnly)

	require.NoError(t, e.comp(t, "grant", "-user", compUser, "-until", day, "-reason", reason, "-apply"))
	ends, found := e.compEndsAt(t, compUser)
	require.True(t, found)
	require.NotNil(t, ends)
	assert.Equal(t, day, ends.UTC().AddDate(0, 0, -1).Format(time.DateOnly), "through the end of the typed day")

	require.NoError(t, e.comp(t, "grant", "-user", compUser, "-forever", "-reason", "open-ended for support", "-apply"))
	ends, found = e.compEndsAt(t, compUser)
	require.True(t, found)
	assert.Nil(t, ends)

	require.NoError(t, e.comp(t, "revoke", "-user", compUser, "-reason", "support case closed", "-apply"))
	_, found = e.compEndsAt(t, compUser)
	assert.False(t, found)

	trail := e.audit(t, compUser)
	require.Len(t, trail, 3)
	for i, want := range []struct{ action, reason string }{
		{"granted", reason}, {"updated", "open-ended for support"}, {"revoked", "support case closed"},
	} {
		assert.Equal(t, want.action, trail[i].action)
		assert.Equal(t, want.reason, trail[i].reason)
		assert.Equal(t, "comp_cli", trail[i].source)
		assert.Equal(t, string(pgtest.RoleCompOperator), trail[i].operator, "the operator is the login's session_user")
	}
	assert.Empty(t, e.audit(t, otherUser), "only the named user is touched")

	logs := e.logs.String()
	assert.Equal(t, 3, strings.Count(logs, `"event":"comp_entitlement_changed"`))
	assert.Contains(t, logs, userhash.NewDev().Hash(domain.UserID(compUser)))
	assert.NotContains(t, logs, compUser, "the log carries the keyed hash, never the id")
	for _, secret := range []string{reason, "open-ended for support", "support case closed"} {
		assert.NotContains(t, logs, secret, "the reason is never logged")
	}
	assert.Contains(t, e.out.String(), string(pgtest.RoleCompOperator))
}

func TestComp_RefusesWhatItCannotDo(t *testing.T) {
	e := newCompEnv(t)

	err := e.comp(t, "revoke", "-user", compUser, "-reason", "nothing to revoke", "-apply")
	assert.ErrorContains(t, err, "no comp")

	err = e.comp(t, "grant", "-user", "0199d4a2-0000-7000-8000-0000000dead0", "-forever", "-reason", reason, "-apply")
	assert.ErrorContains(t, err, "no user")
	assert.Empty(t, e.audit(t, "0199d4a2-0000-7000-8000-0000000dead0"))
}

func TestComp_ListShowsEveryCurrentComp(t *testing.T) {
	e := newCompEnv(t)
	require.NoError(t, e.comp(t, "grant", "-user", compUser, "-until", time.Now().UTC().AddDate(0, 0, 10).Format(time.DateOnly),
		"-reason", reason, "-apply"))
	require.NoError(t, e.comp(t, "grant", "-user", otherUser, "-forever", "-reason", reason, "-apply"))
	e.out.Reset()

	require.NoError(t, e.comp(t, "list"))

	lines := strings.Split(strings.TrimSpace(e.out.String()), "\n")
	require.Len(t, lines, 3, e.out.String())
	assert.Contains(t, lines[1], otherUser, "open-ended first")
	assert.Contains(t, lines[1], "forever")
	assert.Contains(t, lines[2], compUser)
	assert.NotContains(t, e.out.String(), reason)

	require.NoError(t, e.comp(t, "revoke", "-user", otherUser, "-reason", "support case closed", "-apply"))
	e.out.Reset()
	require.NoError(t, e.comp(t, "list"))
	assert.NotContains(t, e.out.String(), otherUser, "a revoked comp is not listed")
}

func TestComp_RefusesAPrivilegedLogin(t *testing.T) {
	e := newCompEnv(t)
	env := map[string]string{"APP_ENV": "dev", "COMP_DATABASE_URL": e.db.URL(t, pgtest.RoleOwner)}
	lookup := func(name string) (string, bool) { v, ok := env[name]; return v, ok }

	err := run(t.Context(), []string{"grant", "-user", compUser, "-forever", "-reason", reason, "-apply"}, lookup, e.out, e.logs)

	require.Error(t, err)
	assert.Contains(t, err.Error(), "role")
	_, found := e.compEndsAt(t, compUser)
	assert.False(t, found)
}
