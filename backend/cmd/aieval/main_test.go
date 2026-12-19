package main

import (
	"context"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

type fakeReader struct {
	reads  int
	result domain.RawDraft
	err    error
}

func (f *fakeReader) Read(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
	f.reads++
	return f.result, domain.Usage{InputTokens: 10, OutputTokens: 5}, f.err
}

func pdfFixtureDir(t *testing.T, ids ...string) string {
	t.Helper()
	dir := t.TempDir()
	source, err := filepath.Abs(filepath.Join("..", "..", "internal", "aiassist", "eval", "testdata"))
	if err != nil {
		t.Fatal(err)
	}
	for _, id := range ids {
		for _, extension := range []string{".pdf", ".truth.json"} {
			name := id + extension
			if err := os.Symlink(filepath.Join(source, name), filepath.Join(dir, name)); err != nil {
				t.Fatal(err)
			}
		}
	}
	return dir
}

func TestRunDryRunDoesNotConstructReader(t *testing.T) {
	var output strings.Builder
	factoryCalled := false
	err := run(context.Background(), []string{"-dir=" + pdfFixtureDir(t, "invoice-10", "invoice-20"), "-dry-run"}, &output, func() time.Time {
		return time.Date(2026, time.December, 12, 0, 0, 0, 0, time.UTC)
	}, runDeps{newReader: func(config.AI) usecase.DocumentReader {
		factoryCalled = true
		return &fakeReader{}
	}})
	if err != nil {
		t.Fatal(err)
	}
	if factoryCalled {
		t.Fatal("dry-run constructed a reader")
	}
	if !strings.Contains(output.String(), "invoice-10") || !strings.Contains(output.String(), "estimated_max_input_tokens=") {
		t.Fatalf("dry-run output missing cases or estimate: %s", output.String())
	}
}

func TestRunLiveWithoutAPIKeyFailsBeforeReaderCall(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "")
	called := false
	err := run(context.Background(), []string{"-dir=" + pdfFixtureDir(t, "invoice-10")}, io.Discard, time.Now, runDeps{newReader: func(config.AI) usecase.DocumentReader {
		called = true
		return &fakeReader{}
	}})
	if err == nil || !strings.Contains(err.Error(), "ANTHROPIC_API_KEY") {
		t.Fatalf("expected missing API key error, got %v", err)
	}
	if called {
		t.Fatal("reader factory called without API key")
	}
}

func TestRunScoresCasesWithFakeReader(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "fake-key")
	reader := &fakeReader{}
	var output strings.Builder
	err := run(context.Background(), []string{"-dir=" + pdfFixtureDir(t, "invoice-10", "invoice-20")}, &output, func() time.Time {
		return time.Date(2026, time.December, 12, 0, 0, 0, 0, time.UTC)
	}, runDeps{newReader: func(config.AI) usecase.DocumentReader { return reader }})
	if err != nil {
		t.Fatal(err)
	}
	if reader.reads != 2 {
		t.Fatalf("reader calls = %d, want 2", reader.reads)
	}
	if !strings.Contains(output.String(), "invoice-10\tpdf") || !strings.Contains(output.String(), "invoice-20\tpdf") || !strings.Contains(output.String(), "\tok\n") {
		t.Fatalf("expected scored PDF rows from fake reader, got: %s", output.String())
	}
}

func TestRunProviderErrorWithEscalationOffScoresZeroAccuracy(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "fake-key")
	reader := &fakeReader{err: errors.New("fake provider failure")}
	var output strings.Builder
	err := run(context.Background(), []string{"-dir=" + pdfFixtureDir(t, "invoice-10")}, &output, time.Now, runDeps{newReader: func(config.AI) usecase.DocumentReader { return reader }})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(output.String(), "\terror\n") || !strings.Contains(output.String(), "all\tissued_on\t0.0%\t0/1") {
		t.Fatalf("expected error status and zero accuracy, got: %s", output.String())
	}
}
