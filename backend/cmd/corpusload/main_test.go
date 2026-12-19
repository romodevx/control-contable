package main

import (
	"bytes"
	"context"
	"strings"
	"testing"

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
