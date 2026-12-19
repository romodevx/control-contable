package main

import (
	"bytes"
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
