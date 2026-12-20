package main

import (
	"bytes"
	"errors"
	"slices"
	"strings"
	"testing"

	"github.com/romodevx/control-contable/backend/cmd/internal/ownerdb"
)

// verifiedOwnerURL passes the TLS guard and fails fast if a command ever dials it.
const verifiedOwnerURL = "postgres://cc_owner@unreachable.invalid/db?sslmode=verify-full&connect_timeout=1"

func guardLookup(env string) func(string) (string, bool) {
	values := map[string]string{"APP_ENV": env, ownerdb.SecretName: verifiedOwnerURL}
	return func(key string) (string, bool) {
		v, ok := values[key]
		return v, ok
	}
}

// LG security M-1: in staging and production every write needs -confirm-production;
// diff, -dry-run and verify stay allowed, and dev is unaffected. A missing dataset
// dir shows the guard runs before the dataset is read.
func TestRun_ProductionGuard(t *testing.T) {
	digest := strings.Repeat("a", 64)
	writes := [][]string{
		{"load", "-dir", "missing-dir"},
		{"approve", "-version", "2027.0", "-cpa-reference", "CPA-1", "-content-digest", digest},
		{"activate", "-version", "2027.0"},
		{"retire", "-version", "2027.0"},
	}
	reads := [][]string{
		{"diff", "-dir", "missing-dir"},
		{"load", "-dir", "missing-dir", "-dry-run"},
		{"verify", "-version", "2027.0"},
	}
	for _, env := range []string{"staging", "production"} {
		for _, args := range writes {
			err := run(t.Context(), args, guardLookup(env), &bytes.Buffer{})
			if !errors.Is(err, ownerdb.ErrWriteNeedsConfirmation) {
				t.Errorf("%s %v: error = %v, want refusal", env, args, err)
			}
			err = run(t.Context(), append(slices.Clone(args), "-confirm-production"), guardLookup(env), &bytes.Buffer{})
			if err == nil || errors.Is(err, ownerdb.ErrWriteNeedsConfirmation) {
				t.Errorf("%s %v -confirm-production: error = %v, want past the guard", env, args, err)
			}
		}
		for _, args := range reads {
			err := run(t.Context(), args, guardLookup(env), &bytes.Buffer{})
			if err == nil || errors.Is(err, ownerdb.ErrWriteNeedsConfirmation) {
				t.Errorf("%s read %v: error = %v, want past the guard", env, args, err)
			}
		}
	}
	for _, args := range writes {
		err := run(t.Context(), args, guardLookup("dev"), &bytes.Buffer{})
		if err == nil || errors.Is(err, ownerdb.ErrWriteNeedsConfirmation) {
			t.Errorf("dev %v: error = %v, want past the guard", args, err)
		}
	}
}

func TestRun_RequiresAppEnv(t *testing.T) {
	lookup := func(key string) (string, bool) {
		if key == ownerdb.SecretName {
			return verifiedOwnerURL, true
		}
		return "", false
	}
	err := run(t.Context(), []string{"activate", "-version", "2027.0"}, lookup, &bytes.Buffer{})
	if err == nil || !strings.Contains(err.Error(), "APP_ENV is required") {
		t.Fatalf("run() error = %v, want APP_ENV required", err)
	}
}
