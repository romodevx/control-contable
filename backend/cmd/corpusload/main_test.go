package main

import (
	"bytes"
	"testing"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/loader"
)

func TestPrintDiff(t *testing.T) {
	var output bytes.Buffer
	err := printDiff(&output, loader.Diff{Added: []string{"LISR:2"}, Removed: []string{"LISR:3"}, Changed: []string{"LISR:1"}})
	if err != nil {
		t.Fatal(err)
	}
	want := "added (1):\nLISR:2\nremoved (1):\nLISR:3\nchanged (1):\nLISR:1\n"
	if output.String() != want {
		t.Fatalf("printDiff() = %q, want %q", output.String(), want)
	}
}
