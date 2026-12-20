package main

import (
	"bytes"
	"context"
	"errors"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/flags"
)

func TestParseCommand(t *testing.T) {
	tests := []struct {
		name    string
		args    []string
		want    command
		wantErr bool
	}{
		{"list", []string{"list"}, command{verb: verbList}, false},
		{"presets", []string{"presets"}, command{verb: verbPresets}, false},
		{"enable", []string{"enable", "module_auth"}, command{verb: verbEnable, arg: "module_auth"}, false},
		{"disable", []string{"disable", "module_auth"}, command{verb: verbDisable, arg: "module_auth"}, false},
		{"apply-preset", []string{"apply-preset", "demo_core"}, command{verb: verbApplyPreset, arg: "demo_core"}, false},
		{"no args", nil, command{}, true},
		{"unknown verb", []string{"toggle", "module_auth"}, command{}, true},
		{"enable without a key", []string{"enable"}, command{}, true},
		{"list with an extra arg", []string{"list", "staging"}, command{}, true},
		{"apply-preset with two names", []string{"apply-preset", "a", "b"}, command{}, true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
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

// memStore is an in-memory flags.AdminStore.
type memStore struct {
	flags   []flags.Flag
	presets []flags.Preset
}

func newMemStore() *memStore {
	return &memStore{
		flags: []flags.Flag{
			{Key: "module_auth", Description: "M1 Auth & Account"},
			{Key: "module_incomes", Description: "M3 Incomes"},
			{Key: "module_taxpayers", Description: "M2 Taxpayers & Onboarding"},
		},
		presets: []flags.Preset{
			{Name: "demo_core", Description: "Core flow", Flags: []string{"module_auth", "module_taxpayers"}},
		},
	}
}

func (s *memStore) List(context.Context) ([]flags.Flag, error) {
	return append([]flags.Flag(nil), s.flags...), nil
}

func (s *memStore) SetEnabled(_ context.Context, key string, enabled bool) (bool, error) {
	for i := range s.flags {
		if s.flags[i].Key == key {
			previous := s.flags[i].Enabled
			s.flags[i].Enabled = enabled
			return previous, nil
		}
	}
	return false, flags.ErrUnknownFlag
}

func (s *memStore) ApplyPreset(ctx context.Context, name string) ([]flags.Flag, error) {
	for _, p := range s.presets {
		if p.Name != name {
			continue
		}
		for i := range s.flags {
			s.flags[i].Enabled = contains(p.Flags, s.flags[i].Key)
		}
		return s.List(ctx)
	}
	return nil, flags.ErrUnknownPreset
}

func (s *memStore) Presets(context.Context) ([]flags.Preset, error) { return s.presets, nil }

func contains(list []string, s string) bool {
	for _, v := range list {
		if v == s {
			return true
		}
	}
	return false
}

func runOn(t *testing.T, store *memStore, args ...string) (string, error) {
	t.Helper()
	cmd, err := parseCommand(args)
	require.NoError(t, err)
	var out bytes.Buffer
	err = perform(t.Context(), cmd, flags.NewAdmin(store), &out)
	return out.String(), err
}

func TestListPrintsATableAndASummary(t *testing.T) {
	store := newMemStore()
	store.flags[0].Enabled = true

	out, err := runOn(t, store, "list")

	require.NoError(t, err)
	assert.Equal(t, ""+
		"KEY               STATE  REQUIRES          DESCRIPTION\n"+
		"module_auth       ON     -                 M1 Auth & Account\n"+
		"module_incomes    off    module_taxpayers  M3 Incomes\n"+
		"module_taxpayers  off    -                 M2 Taxpayers & Onboarding\n"+
		"1 of 3 modules ON\n", out)
}

// withTaxEngine adds module_tax_engine, whose declared prerequisite is
// module_taxpayers (flags.Prerequisites).
func withTaxEngine(store *memStore, enabled bool) *memStore {
	store.flags = append(store.flags, flags.Flag{Key: "module_tax_engine", Enabled: enabled, Description: "M5 Tax Engine"})
	return store
}

// A module whose prerequisite is OFF is hidden by the API (404, absent from
// GET /v1/flags); the CLI says so instead of showing it ON.
func TestListShowsAModuleHiddenByAnOffPrerequisite(t *testing.T) {
	store := withTaxEngine(newMemStore(), true)
	store.flags[0].Enabled = true

	out, err := runOn(t, store, "list")

	require.NoError(t, err)
	assert.Contains(t, out, "module_tax_engine  hidden  module_taxpayers  M5 Tax Engine\n")
	assert.Contains(t, out, "1 of 4 modules ON\n")
	assert.Contains(t, out, "module_tax_engine is hidden until module_taxpayers is ON\n")
}

func TestListShowsAModuleWhosePrerequisiteIsOn(t *testing.T) {
	store := withTaxEngine(newMemStore(), true)
	store.flags[2].Enabled = true // module_taxpayers

	out, err := runOn(t, store, "list")

	require.NoError(t, err)
	assert.Contains(t, out, "module_tax_engine  ON     module_taxpayers  M5 Tax Engine\n")
	assert.Contains(t, out, "2 of 4 modules ON\n")
	assert.NotContains(t, out, "hidden")
}

func TestEnableWarnsWhenAPrerequisiteIsOff(t *testing.T) {
	out, err := runOn(t, withTaxEngine(newMemStore(), false), "enable", "module_tax_engine")

	require.NoError(t, err)
	assert.Contains(t, out, "module_tax_engine: off -> ON\n")
	assert.Contains(t, out, "module_tax_engine is hidden until module_taxpayers is ON\n")
}

func TestDisableWarnsWhatItHides(t *testing.T) {
	store := withTaxEngine(newMemStore(), true)
	store.flags[2].Enabled = true // module_taxpayers

	out, err := runOn(t, store, "disable", "module_taxpayers")

	require.NoError(t, err)
	assert.Contains(t, out, "module_taxpayers: ON -> off\n")
	assert.Contains(t, out, "module_tax_engine is hidden until module_taxpayers is ON\n")
}

func TestEnableReportsTheTransition(t *testing.T) {
	store := newMemStore()

	out, err := runOn(t, store, "enable", "module_incomes")
	require.NoError(t, err)
	assert.Contains(t, out, "module_incomes: off -> ON\n")
	assert.Contains(t, out, "within 5s", "says when running API instances see it")

	out, err = runOn(t, store, "enable", "module_incomes")
	require.NoError(t, err)
	assert.Contains(t, out, "module_incomes: already ON (no change)\n")
}

func TestDisableReportsTheTransition(t *testing.T) {
	store := newMemStore()
	store.flags[0].Enabled = true

	out, err := runOn(t, store, "disable", "module_auth")
	require.NoError(t, err)
	assert.Contains(t, out, "module_auth: ON -> off\n")

	out, err = runOn(t, store, "disable", "module_auth")
	require.NoError(t, err)
	assert.Contains(t, out, "module_auth: already off (no change)\n")
}

func TestApplyPresetPrintsTheResultingState(t *testing.T) {
	store := newMemStore()
	store.flags[1].Enabled = true // module_incomes, not in demo_core

	out, err := runOn(t, store, "apply-preset", "demo_core")

	require.NoError(t, err)
	assert.Contains(t, out, "applied preset demo_core\n")
	assert.Contains(t, out, "module_incomes    off  ")
	assert.Contains(t, out, "module_auth       ON   ")
	assert.Contains(t, out, "2 of 3 modules ON\n")
}

func TestPresetsListsEachPresetWithItsFlags(t *testing.T) {
	out, err := runOn(t, newMemStore(), "presets")

	require.NoError(t, err)
	assert.Equal(t, "demo_core  Core flow\n  module_auth, module_taxpayers\n", out)
}

func TestErrorsAreActionable(t *testing.T) {
	tests := []struct {
		name string
		args []string
		want error
	}{
		{"unknown flag", []string{"enable", "module_ghost"}, flags.ErrUnknownFlag},
		{"malformed key", []string{"enable", "Module-Auth"}, flags.ErrInvalidKey},
		{"unknown preset", []string{"apply-preset", "demo_ghost"}, flags.ErrUnknownPreset},
		{"malformed preset", []string{"apply-preset", "Demo Core"}, flags.ErrInvalidPresetName},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, err := runOn(t, newMemStore(), tc.args...)
			assert.ErrorIs(t, err, tc.want)
		})
	}
}

func TestRunNeedsTheOwnerURL(t *testing.T) {
	noEnv := func(string) (string, bool) { return "", false }

	err := run(t.Context(), []string{"list"}, noEnv, &bytes.Buffer{})

	require.Error(t, err)
	assert.Contains(t, err.Error(), envDatabaseURL)
}

func TestRunRejectsBadUsageBeforeConnecting(t *testing.T) {
	looked := false
	lookup := func(string) (string, bool) { looked = true; return "", false }

	err := run(t.Context(), []string{"frobnicate"}, lookup, &bytes.Buffer{})

	require.True(t, errors.Is(err, errUsage))
	assert.False(t, looked)
}

func TestRunRequiresAppEnv(t *testing.T) {
	env := lookupFrom(map[string]string{envDatabaseURL: "postgres://cc_owner@unreachable.invalid/db?sslmode=disable"})

	err := run(t.Context(), []string{"list"}, env, &bytes.Buffer{})

	require.ErrorContains(t, err, "APP_ENV")
}

// REL-1 code-gate: like cmd/migrate (REL-09 F3), the owner connection must verify the
// server certificate outside dev, before anything is dialed.
func TestRunRefusesUnverifiedTLSOutsideDev(t *testing.T) {
	tests := []struct {
		name    string
		appEnv  string
		sslmode string
		refused bool
	}{
		{name: "production require", appEnv: "production", sslmode: "require", refused: true},
		{name: "staging disable", appEnv: "staging", sslmode: "disable", refused: true},
		{name: "staging missing", appEnv: "staging", sslmode: "", refused: true},
		{name: "production verify-ca without a root cert", appEnv: "production", sslmode: "verify-ca", refused: true},
		{name: "production verify-full", appEnv: "production", sslmode: "verify-full"},
		{name: "staging verify-full", appEnv: "staging", sslmode: "verify-full"},
		{name: "dev disable", appEnv: "dev", sslmode: "disable"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			dsn := "postgres://cc_owner@unreachable.invalid/db?connect_timeout=1"
			if tc.sslmode != "" {
				dsn += "&sslmode=" + tc.sslmode
			}
			env := lookupFrom(map[string]string{"APP_ENV": tc.appEnv, envDatabaseURL: dsn})

			err := run(t.Context(), []string{"list"}, env, &bytes.Buffer{})

			require.Error(t, err, "the database is unreachable either way")
			if tc.refused {
				require.ErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)
				return
			}
			assert.NotErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)
		})
	}
}

func lookupFrom(env map[string]string) config.Lookup {
	return func(key string) (string, bool) {
		v, ok := env[key]
		return v, ok
	}
}
