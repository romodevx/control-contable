package main

import (
	"io"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

const (
	compUser = "0199d4a2-0000-7000-8000-00000000c0a1"
	reason   = "App Review demo account"
)

var now = time.Date(2026, time.December, 19, 18, 30, 0, 0, time.UTC)

var (
	local      = target{env: config.EnvDev, loopback: true}
	devRemote  = target{env: config.EnvDev}
	staging    = target{env: config.EnvStaging}
	production = target{env: config.EnvProduction, loopback: true} // through the Auth Proxy: loopback, still production
)

func parse(t *testing.T, tgt target, args ...string) (command, error) {
	t.Helper()
	return parseCommand(args, tgt, now, io.Discard)
}

func TestParseCommand_Grant(t *testing.T) {
	t.Run("a dated grant runs through the end of that UTC day", func(t *testing.T) {
		cmd, err := parse(t, local, "grant", "-user", strings.ToUpper(compUser), "-until", "2027-01-31", "-reason", reason)

		require.NoError(t, err)
		assert.Equal(t, actionGrant, cmd.action)
		assert.Equal(t, compUser, cmd.user, "canonical lower case")
		require.NotNil(t, cmd.until)
		assert.Equal(t, time.Date(2027, time.February, 1, 0, 0, 0, 0, time.UTC), *cmd.until)
		assert.Equal(t, reason, cmd.reason)
		assert.False(t, cmd.apply, "dry run by default")
	})

	t.Run("-forever in dev needs no second confirmation", func(t *testing.T) {
		cmd, err := parse(t, local, "grant", "-user", compUser, "-forever", "-reason", reason, "-apply")
		require.NoError(t, err)
		assert.Nil(t, cmd.until)
		assert.True(t, cmd.apply)
	})

	refused := []struct {
		name string
		tgt  target
		args []string
		want string
	}{
		{"no until nor forever", local, []string{"-user", compUser, "-reason", reason}, "-until"},
		{"both until and forever", local, []string{"-user", compUser, "-until", "2027-01-31", "-forever", "-reason", reason}, "-until"},
		{"until in the past", local, []string{"-user", compUser, "-until", "2026-12-18", "-reason", reason}, "future"},
		{"until beyond 365 days", local, []string{"-user", compUser, "-until", "2027-12-20", "-reason", reason}, "365"},
		{"until not a date", local, []string{"-user", compUser, "-until", "soon", "-reason", reason}, "YYYY-MM-DD"},
		{"no user", local, []string{"-until", "2027-01-31", "-reason", reason}, "-user"},
		{"user not a uuid", local, []string{"-user", "ana@example.mx", "-until", "2027-01-31", "-reason", reason}, "-user"},
		{"no reason", local, []string{"-user", compUser, "-until", "2027-01-31"}, "-reason"},
		{"reason too short", local, []string{"-user", compUser, "-until", "2027-01-31", "-reason", "qa"}, "-reason"},
		{"reason too long", local, []string{"-user", compUser, "-until", "2027-01-31", "-reason", strings.Repeat("x", 201)}, "-reason"},
		{"forever in staging without the second confirmation", staging,
			[]string{"-user", compUser, "-forever", "-reason", reason}, "-confirm-forever"},
		{"forever in production with another user's id", production,
			[]string{"-user", compUser, "-forever", "-reason", reason, "-confirm-forever", "0199d4a2-0000-7000-8000-00000000c0b2"}, "-confirm-forever"},
		{"apply on a remote dev database without -confirm=dev", devRemote,
			[]string{"-user", compUser, "-forever", "-reason", reason, "-apply"}, "-confirm"},
		{"apply in production without -confirm", production,
			[]string{"-user", compUser, "-until", "2027-01-31", "-reason", reason, "-apply"}, "-confirm"},
		{"apply in production confirming staging", production,
			[]string{"-user", compUser, "-until", "2027-01-31", "-reason", reason, "-apply", "-confirm", "staging"}, "-confirm"},
		{"apply in staging with a case-folded confirmation", staging,
			[]string{"-user", compUser, "-until", "2027-01-31", "-reason", reason, "-apply", "-confirm", "Staging"}, "-confirm"},
		{"a wrong confirmation refuses even locally", local,
			[]string{"-user", compUser, "-until", "2027-01-31", "-reason", reason, "-confirm", "production"}, "-confirm"},
		{"a stray argument", local, []string{"-user", compUser, "-until", "2027-01-31", "-reason", reason, "extra"}, "unexpected"},
	}
	for _, tt := range refused {
		t.Run("refused: "+tt.name, func(t *testing.T) {
			_, err := parse(t, tt.tgt, append([]string{"grant"}, tt.args...)...)
			require.Error(t, err)
			assert.Contains(t, err.Error(), tt.want)
			assert.NotContains(t, err.Error(), reason, "the reason never reaches an error")
		})
	}

	t.Run("production with every confirmation", func(t *testing.T) {
		cmd, err := parse(t, production, "grant", "-user", compUser, "-forever", "-reason", reason,
			"-confirm-forever", strings.ToUpper(compUser), "-apply", "-confirm", "production")
		require.NoError(t, err)
		assert.Nil(t, cmd.until)
		assert.True(t, cmd.apply)
	})
}

func TestParseCommand_RevokeAndList(t *testing.T) {
	cmd, err := parse(t, staging, "revoke", "-user", compUser, "-reason", reason, "-apply", "-confirm", "staging")
	require.NoError(t, err)
	assert.Equal(t, command{action: actionRevoke, user: compUser, reason: reason, apply: true}, cmd)

	for name, args := range map[string][]string{
		"revoke without a reason": {"revoke", "-user", compUser},
		"revoke with until":       {"revoke", "-user", compUser, "-reason", reason, "-until", "2027-01-31"},
		"revoke with forever":     {"revoke", "-user", compUser, "-reason", reason, "-forever"},
		"list with a user":        {"list", "-user", compUser},
		"no action":               {},
		"unknown action":          {"extend", "-user", compUser},
	} {
		_, err := parse(t, local, args...)
		assert.Error(t, err, name)
	}

	cmd, err = parse(t, production, "list")
	require.NoError(t, err, "reading needs no confirmation")
	assert.Equal(t, actionList, cmd.action)
}

func TestTargetOf(t *testing.T) {
	tests := []struct {
		env  config.Environment
		dsn  string
		want target
	}{
		{config.EnvDev, "postgres://op@localhost:5432/cc?sslmode=disable", target{env: config.EnvDev, loopback: true}},
		{config.EnvDev, "postgres://op@127.0.0.1/cc", target{env: config.EnvDev, loopback: true}},
		{config.EnvDev, "postgres://op@[::1]:5432/cc", target{env: config.EnvDev, loopback: true}},
		{config.EnvDev, "host=/var/run/postgresql dbname=cc", target{env: config.EnvDev, loopback: true}},
		{config.EnvDev, "dbname=cc user=op", target{env: config.EnvDev, loopback: true}},
		{config.EnvDev, "postgres://op@db.internal/cc", target{env: config.EnvDev}},
		{config.EnvDev, "host=10.0.0.5 dbname=cc", target{env: config.EnvDev}},
		{config.EnvProduction, "postgres://op@127.0.0.1/cc", target{env: config.EnvProduction, loopback: true}},
	}
	for _, tt := range tests {
		got := targetOf(tt.env, tt.dsn)
		assert.Equal(t, tt.want, got, tt.dsn)
		assert.Equal(t, tt.want.env == config.EnvDev && tt.want.loopback, got.isLocal(), tt.dsn)
	}
}
