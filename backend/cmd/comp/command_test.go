package main

import (
	"io"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const (
	compUser = "0199d4a2-0000-7000-8000-00000000c0a1"
	reason   = "App Review demo account"
)

var now = time.Date(2026, time.December, 19, 18, 30, 0, 0, time.UTC)

// Targets as the database reports them (deployment_marker, session_user) plus the
// DSN's loopback-ness. The Auth Proxy listens on loopback, so production through it
// is loopback too.
var (
	compose        = target{operator: localOperator, loopback: true}
	markedLocal    = target{marker: "local", operator: localOperator, loopback: true}
	devCompose     = target{marker: "dev", operator: localOperator, loopback: true}
	devShared      = target{marker: "dev", operator: "ops@example.test", loopback: true}
	staging        = target{marker: "staging", operator: "ops@example.test", loopback: true}
	production     = target{marker: "production", operator: "ops@example.test", loopback: true}
	unmarkedProxy  = target{operator: "ops@example.test", loopback: true}
	unmarkedRemote = target{operator: localOperator}
)

func parse(t *testing.T, args ...string) (command, error) {
	t.Helper()
	return parseCommand(args, now, io.Discard)
}

func TestParseCommand_Grant(t *testing.T) {
	t.Run("a dated grant runs through the end of that UTC day", func(t *testing.T) {
		cmd, err := parse(t, "grant", "-user", strings.ToUpper(compUser), "-until", "2027-01-31", "-reason", reason)

		require.NoError(t, err)
		assert.Equal(t, actionGrant, cmd.action)
		assert.Equal(t, compUser, cmd.user, "canonical lower case")
		require.NotNil(t, cmd.until)
		assert.Equal(t, time.Date(2027, time.February, 1, 0, 0, 0, 0, time.UTC), *cmd.until)
		assert.Equal(t, reason, cmd.reason)
		assert.False(t, cmd.apply, "dry run by default")
	})

	refused := []struct {
		name string
		args []string
		want string
	}{
		{"no until nor forever", []string{"-user", compUser, "-reason", reason}, "-until"},
		{"both until and forever", []string{"-user", compUser, "-until", "2027-01-31", "-forever", "-reason", reason}, "-until"},
		{"until in the past", []string{"-user", compUser, "-until", "2026-12-18", "-reason", reason}, "future"},
		{"until beyond 365 days", []string{"-user", compUser, "-until", "2027-12-20", "-reason", reason}, "365"},
		{"until not a date", []string{"-user", compUser, "-until", "soon", "-reason", reason}, "YYYY-MM-DD"},
		{"confirm-forever on a dated grant", []string{"-user", compUser, "-until", "2027-01-31", "-reason", reason, "-confirm-forever", compUser}, "-confirm-forever"},
		{"no user", []string{"-until", "2027-01-31", "-reason", reason}, "-user"},
		{"user not a uuid", []string{"-user", "ana@example.com", "-until", "2027-01-31", "-reason", reason}, "-user"},
		{"no reason", []string{"-user", compUser, "-until", "2027-01-31"}, "-reason"},
		{"reason too short", []string{"-user", compUser, "-until", "2027-01-31", "-reason", "qa"}, "-reason"},
		{"reason too long", []string{"-user", compUser, "-until", "2027-01-31", "-reason", strings.Repeat("x", 201)}, "-reason"},
		{"a stray argument", []string{"-user", compUser, "-until", "2027-01-31", "-reason", reason, "extra"}, "unexpected"},
	}
	for _, tt := range refused {
		t.Run("refused: "+tt.name, func(t *testing.T) {
			_, err := parse(t, append([]string{"grant"}, tt.args...)...)
			require.Error(t, err)
			assert.Contains(t, err.Error(), tt.want)
			assert.NotContains(t, err.Error(), reason, "the reason never reaches an error")
		})
	}
}

func TestParseCommand_RevokeAndList(t *testing.T) {
	cmd, err := parse(t, "revoke", "-user", compUser, "-reason", reason, "-apply", "-confirm", "staging")
	require.NoError(t, err)
	assert.Equal(t, command{action: actionRevoke, user: compUser, reason: reason, apply: true, confirm: "staging"}, cmd)

	for name, args := range map[string][]string{
		"revoke without a reason": {"revoke", "-user", compUser},
		"revoke with until":       {"revoke", "-user", compUser, "-reason", reason, "-until", "2027-01-31"},
		"revoke with forever":     {"revoke", "-user", compUser, "-reason", reason, "-forever"},
		"list with a user":        {"list", "-user", compUser},
		"list with apply":         {"list", "-apply"},
		"no action":               {},
		"unknown action":          {"extend", "-user", compUser},
	} {
		_, err := parse(t, args...)
		assert.Error(t, err, name)
	}

	cmd, err = parse(t, "list")
	require.NoError(t, err)
	assert.Equal(t, actionList, cmd.action)
}

// TestAuthorize: the environment is the database's marker row, never APP_ENV (R1, R3).
func TestAuthorize(t *testing.T) {
	mustParse := func(t *testing.T, args ...string) command {
		t.Helper()
		cmd, err := parse(t, args...)
		require.NoError(t, err)
		return cmd
	}
	dated := []string{"grant", "-user", compUser, "-until", "2027-01-31", "-reason", reason, "-apply"}
	forever := []string{"grant", "-user", compUser, "-forever", "-reason", reason, "-apply"}
	with := func(base []string, extra ...string) []string { return append(append([]string{}, base...), extra...) }

	allowed := []struct {
		name string
		tgt  target
		args []string
		env  string
	}{
		{"an unmarked compose database is local", compose, dated, "local"},
		{"forever on the compose database needs no second confirmation", compose, forever, "local"},
		{"a database marked local", markedLocal, forever, "local"},
		{"a dev-marked compose database writes without -confirm", devCompose, dated, "dev"},
		{"the shared dev database with -confirm=dev", devShared, with(dated, "-confirm", "dev"), "dev"},
		{"forever on dev needs no second confirmation", devShared, with(forever, "-confirm", "dev"), "dev"},
		{"a dry run on the shared dev database needs no -confirm", devShared, []string{"grant", "-user", compUser, "-forever", "-reason", reason}, "dev"},
		{"production with -confirm", production, with(dated, "-confirm", "production"), "production"},
		{"production forever with every confirmation", production,
			with(forever, "-confirm", "production", "-confirm-forever", strings.ToUpper(compUser)), "production"},
		{"a dry run in production needs no -confirm", production, []string{"grant", "-user", compUser, "-until", "2027-01-31", "-reason", reason}, "production"},
		{"list in production needs no -confirm", production, []string{"list"}, "production"},
		{"revoke in staging with -confirm", staging, []string{"revoke", "-user", compUser, "-reason", reason, "-apply", "-confirm", "staging"}, "staging"},
	}
	for _, tt := range allowed {
		t.Run("allowed: "+tt.name, func(t *testing.T) {
			env, err := mustParse(t, tt.args...).authorize(tt.tgt)
			require.NoError(t, err)
			assert.Equal(t, tt.env, env)
		})
	}

	refused := []struct {
		name string
		tgt  target
		args []string
		want string
	}{
		{"production without -confirm", production, dated, "-confirm=production"},
		{"production confirming dev (the laptop's APP_ENV)", production, with(dated, "-confirm", "dev"), "does not match"},
		{"staging with a case-folded confirmation", staging, with(dated, "-confirm", "Staging"), "does not match"},
		{"a wrong confirmation refuses even locally", compose, with(dated, "-confirm", "production"), "does not match"},
		{"forever in staging without the second confirmation", staging, with(forever, "-confirm", "staging"), "-confirm-forever"},
		{"forever in production with another user's id", production,
			with(forever, "-confirm", "production", "-confirm-forever", "0199d4a2-0000-7000-8000-00000000c0b2"), "-confirm-forever"},
		{"forever dry run in production without the second confirmation", production,
			[]string{"grant", "-user", compUser, "-forever", "-reason", reason}, "-confirm-forever"},
		{"an unmarked database through the proxy", unmarkedProxy, dated, "deployment_marker"},
		{"an unmarked remote database, even as the local login", unmarkedRemote, dated, "deployment_marker"},
		{"list on an unmarked shared database", unmarkedProxy, []string{"list"}, "deployment_marker"},
		{"the shared dev database (through the proxy) without -confirm", devShared, dated, "-confirm=dev"},
	}
	for _, tt := range refused {
		t.Run("refused: "+tt.name, func(t *testing.T) {
			_, err := mustParse(t, tt.args...).authorize(tt.tgt)
			require.Error(t, err)
			assert.Contains(t, err.Error(), tt.want)
			assert.NotContains(t, err.Error(), reason)
		})
	}
}

func TestDSNLoopback(t *testing.T) {
	tests := map[string]bool{
		"postgres://op@localhost:5432/cc?sslmode=disable": true,
		"postgres://op@127.0.0.1/cc":                      true,
		"postgres://op@[::1]:5432/cc":                     true,
		"host=/var/run/postgresql dbname=cc":              true,
		"dbname=cc user=op":                               true,
		"postgres://op@db.internal/cc":                    false,
		"host=10.0.0.5 dbname=cc":                         false,
	}
	for dsn, want := range tests {
		assert.Equal(t, want, dsnLoopback(dsn), dsn)
	}
}
