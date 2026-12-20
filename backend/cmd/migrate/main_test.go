package main

import (
	"bytes"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

func TestParseCommand(t *testing.T) {
	tests := []struct {
		args    []string
		want    command
		wantErr bool
	}{
		{args: []string{"up"}, want: cmdUp},
		{args: []string{"down"}, want: cmdDown},
		{args: []string{"status"}, want: cmdStatus},
		{args: nil, wantErr: true},
		{args: []string{"reset"}, wantErr: true},
		{args: []string{"up", "extra"}, wantErr: true},
	}
	for _, tc := range tests {
		t.Run(fmtArgs(tc.args), func(t *testing.T) {
			got, err := parseCommand(tc.args)
			if tc.wantErr {
				require.ErrorIs(t, err, errUsage)
				return
			}
			require.NoError(t, err)
			assert.Equal(t, tc.want, got)
		})
	}
}

func TestRun_RequiresTheOwnerDatabaseURL(t *testing.T) {
	noEnv := func(string) (string, bool) { return "", false }

	err := run(t.Context(), []string{"status"}, noEnv, &bytes.Buffer{})

	require.Error(t, err)
	assert.Contains(t, err.Error(), envDatabaseURL)
}

func TestRun_RejectsUsageBeforeTouchingTheDatabase(t *testing.T) {
	env := lookupFrom(map[string]string{"APP_ENV": "dev", envDatabaseURL: "postgres://unreachable.invalid/db"})

	err := run(t.Context(), []string{"sideways"}, env, &bytes.Buffer{})

	require.ErrorIs(t, err, errUsage)
}

func TestRun_RequiresAppEnv(t *testing.T) {
	env := lookupFrom(map[string]string{envDatabaseURL: "postgres://unreachable.invalid/db"})

	err := run(t.Context(), []string{"status"}, env, &bytes.Buffer{})

	require.ErrorContains(t, err, "APP_ENV")
}

// verifiedURL passes the TLS guard and fails fast if a test ever reaches the network.
const verifiedURL = "postgres://cc_owner@unreachable.invalid/db?sslmode=verify-full&connect_timeout=1"

// REL-09 F7: `down` can run a contract-step rollback as cc_owner, so production
// refuses it before touching the database unless MIGRATE_ALLOW_DOWN=break-glass.
func TestRun_DownInProductionNeedsBreakGlass(t *testing.T) {
	tests := []struct {
		name        string
		env         map[string]string
		args        []string
		wantRefused bool
	}{
		{name: "production down refused", env: map[string]string{"APP_ENV": "production"}, args: []string{"down"}, wantRefused: true},
		{
			name: "production down with another value refused", args: []string{"down"}, wantRefused: true,
			env: map[string]string{"APP_ENV": "production", envAllowDown: "true"},
		},
		{name: "production down with break-glass", env: map[string]string{"APP_ENV": "production", envAllowDown: "break-glass"}, args: []string{"down"}},
		{name: "production up", env: map[string]string{"APP_ENV": "production"}, args: []string{"up"}},
		{name: "staging down", env: map[string]string{"APP_ENV": "staging"}, args: []string{"down"}},
		{name: "dev down", env: map[string]string{"APP_ENV": "dev"}, args: []string{"down"}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			tt.env[envDatabaseURL] = verifiedURL

			err := run(t.Context(), tt.args, lookupFrom(tt.env), &bytes.Buffer{})

			require.Error(t, err, "the database is unreachable either way")
			if tt.wantRefused {
				require.ErrorIs(t, err, errDownRefused)
				return
			}
			assert.NotErrorIs(t, err, errDownRefused)
		})
	}
}

// REL-09 F3: outside dev the owner connection must verify the server certificate.
func TestRun_RefusesUnverifiedTLSOutsideDev(t *testing.T) {
	env := lookupFrom(map[string]string{
		"APP_ENV": "production", envDatabaseURL: "postgres://cc_owner@unreachable.invalid/db?sslmode=require",
	})

	err := run(t.Context(), []string{"up"}, env, &bytes.Buffer{})

	require.ErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)
}

func lookupFrom(env map[string]string) config.Lookup {
	return func(key string) (string, bool) {
		v, ok := env[key]
		return v, ok
	}
}

func fmtArgs(args []string) string {
	if len(args) == 0 {
		return "no-args"
	}
	var b bytes.Buffer
	for i, a := range args {
		if i > 0 {
			b.WriteByte('_')
		}
		b.WriteString(a)
	}
	return b.String()
}
