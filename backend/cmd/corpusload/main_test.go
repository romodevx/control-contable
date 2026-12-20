package main

import (
	"bytes"
	"context"
	"errors"
	"slices"
	"strings"
	"testing"

	"github.com/romodevx/control-contable/backend/cmd/internal/ownerdb"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/loader"
)

func TestPrintDiff(t *testing.T) {
	var output bytes.Buffer
	err := printDiff(&output, loader.Diff{Added: []string{"LISR:2"}, Removed: []string{"LISR:3"}, Changed: []string{"LISR:1"}, RefsAdded: []string{"612/fisica/papeleria/LISR:103"}})
	if err != nil {
		t.Fatal(err)
	}
	want := "added (1):\nLISR:2\nremoved (1):\nLISR:3\nchanged (1):\nLISR:1\nrule refs added (1):\n612/fisica/papeleria/LISR:103\nrule refs removed (0):\n"
	if output.String() != want {
		t.Fatalf("printDiff() = %q, want %q", output.String(), want)
	}
}

func TestPrintDryRunIncludesCanonicalDigest(t *testing.T) {
	var output bytes.Buffer
	digest := strings.Repeat("a", 64)
	err := printDryRun(&output, digest, loader.Diff{Added: []string{"LISR:1"}})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(output.String(), "content digest: "+digest+"\n") {
		t.Fatalf("dry-run output = %q, missing digest", output.String())
	}
}

func TestPrintUnresolved(t *testing.T) {
	var output bytes.Buffer
	if err := printUnresolved(&output, []string{"612/fisica/papeleria LISR:999"}); err != nil {
		t.Fatal(err)
	}
	if got, want := output.String(), "unresolved refs (1):\n612/fisica/papeleria LISR:999\n"; got != want {
		t.Fatalf("printUnresolved() = %q, want %q", got, want)
	}
}

func TestReportUnresolvedReturnsErrorForUnresolvedKeys(t *testing.T) {
	var output bytes.Buffer
	err := reportUnresolved(&output, []string{"612/fisica/papeleria LISR:999"})
	if err == nil || err.Error() != "1 unresolved legal references" {
		t.Fatalf("reportUnresolved() error = %v, want non-zero result for unresolved key", err)
	}
	if !bytes.Contains(output.Bytes(), []byte("LISR:999")) {
		t.Fatalf("reportUnresolved() output %q omits unresolved key", output.String())
	}
}

func TestRunVerifyRefsExitCodes(t *testing.T) {
	tests := []struct {
		name       string
		unresolved []string
		wantErr    bool
	}{
		{name: "unresolved refs", unresolved: []string{"612/fisica/papeleria LISR:999"}, wantErr: true},
		{name: "resolved refs", unresolved: []string{}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			var output bytes.Buffer
			err := runVerifyRefs(t.Context(), &output, "2027.0", func(context.Context, string) ([]string, error) {
				return tt.unresolved, nil
			})
			if (err != nil) != tt.wantErr {
				t.Fatalf("runVerifyRefs() error = %v, want error %v", err, tt.wantErr)
			}
		})
	}
}

func TestVerifyRefsRejectsFlagsThatDoNotApply(t *testing.T) {
	tests := [][]string{
		{"verify-refs", "-version", "2027.0", "-dry-run"},
		{"verify-refs", "-version", "2027.0", "-allow-low-confidence"},
		{"verify-refs", "-version", "2027.0", "-dir", "somewhere"},
		{"verify-refs", "-version", "2027.0", "-cpa-reference", "CPA-1"},
	}
	for _, args := range tests {
		err := run(t.Context(), args, func(string) (string, bool) { return "", false }, &bytes.Buffer{})
		if err == nil {
			t.Errorf("run(%v) error = nil, want invalid flag error", args)
		}
	}
}

func TestApproveRequiresValidCPAReferenceAndContentDigestBeforeDatabaseAccess(t *testing.T) {
	lookupCalled := false
	lookup := func(string) (string, bool) { lookupCalled = true; return "", false }
	for _, args := range [][]string{
		{"approve", "-version", "2027.0", "-cpa-reference", "CPA-1"},
		{"approve", "-version", "2027.0", "-cpa-reference", "bad\nref", "-content-digest", strings.Repeat("a", 64)},
		{"approve", "-version", "2027.0", "-cpa-reference", "CPA-1", "-content-digest", strings.Repeat("g", 64)},
	} {
		if err := run(t.Context(), args, lookup, &bytes.Buffer{}); err == nil {
			t.Errorf("run(%v) error = nil, want CLI validation error", args)
		}
	}
	if lookupCalled {
		t.Fatal("invalid approve args accessed DATABASE_URL_OWNER")
	}
}

// verifiedOwnerURL passes the TLS guard and fails fast if a command ever dials it.
const verifiedOwnerURL = "postgres://cc_owner@unreachable.invalid/db?sslmode=verify-full&connect_timeout=1"

// LG security M-1: in staging and production every write needs -confirm-production;
// read-only commands and dev are unaffected. A missing dataset dir shows the guard
// runs before the dataset is read.
func TestRun_ProductionGuard(t *testing.T) {
	digest := strings.Repeat("a", 64)
	writes := [][]string{
		{"load", "-dir", "missing-dir"},
		{"approve", "-version", "2027.0", "-cpa-reference", "CPA-1", "-content-digest", digest},
		{"activate", "-version", "2027.0"},
		{"retire", "-version", "2027.0"},
	}
	reads := [][]string{
		{"load", "-dir", "missing-dir", "-dry-run"},
		{"verify-refs", "-version", "2027.0"},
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

func guardLookup(env string) func(string) (string, bool) {
	values := map[string]string{"APP_ENV": env, ownerdb.SecretName: verifiedOwnerURL}
	return func(key string) (string, bool) {
		v, ok := values[key]
		return v, ok
	}
}
