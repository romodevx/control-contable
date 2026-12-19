// Command corpusingest downloads pinned official legal sources and writes reviewable
// passage JSONL plus a deterministic manifest. It never connects to a database.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
)

type config struct {
	Version string          `json:"version"`
	Sources []ingest.Source `json:"sources"`
}

func main() {
	if err := run(context.Background(), os.Args[1:], os.Stdout, os.LookupEnv); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string, out io.Writer, lookup func(string) (string, bool)) error {
	flags := flag.NewFlagSet("corpusingest", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	configPath := flags.String("config", "", "JSON source list with version and pinned source metadata")
	outputDir := flags.String("out", "legalcorpus", "output directory for manifest and passages")
	maxBytes := flags.Int64("max-bytes", 32<<20, "maximum bytes per source")
	timeout := flags.Duration("timeout", 30*time.Second, "request timeout")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 {
		return errors.New("unexpected positional arguments")
	}
	if *configPath == "" {
		*configPath, _ = lookup("LEGALCORPUS_CONFIG")
	}
	if strings.TrimSpace(*configPath) == "" {
		return errors.New("-config or LEGALCORPUS_CONFIG is required")
	}
	if *maxBytes <= 0 || *timeout <= 0 {
		return errors.New("-max-bytes and -timeout must be positive")
	}
	b, err := os.ReadFile(*configPath)
	if err != nil {
		return fmt.Errorf("read source config: %w", err)
	}
	var cfg config
	if err := json.Unmarshal(b, &cfg); err != nil {
		return fmt.Errorf("decode source config: %w", err)
	}
	if !validVersion(cfg.Version) {
		return fmt.Errorf("invalid corpus version %q (expected YYYY.N)", cfg.Version)
	}
	if len(cfg.Sources) == 0 {
		return errors.New("source list is empty")
	}
	downloader := ingest.Downloader{Client: ingest.HTTPClient{Timeout: *timeout}, MaxBytes: *maxBytes}
	extractor := ingest.TextExtractor{}
	passages := make(map[string][]ingest.Passage, len(cfg.Sources))
	sourceBodies := make(map[string][]byte, len(cfg.Sources))
	for _, source := range cfg.Sources {
		if _, exists := passages[source.Code]; exists {
			return fmt.Errorf("duplicate source code %s", source.Code)
		}
		body, err := downloader.Fetch(ctx, source)
		if err != nil {
			return err
		}
		text, err := extractor.Extract(body, "application/octet-stream")
		if err != nil {
			return fmt.Errorf("extract %s: %w", source.Code, err)
		}
		items, err := ingest.Split(source.Code, text)
		if err != nil {
			return fmt.Errorf("split %s: %w", source.Code, err)
		}
		passages[source.Code] = items
		sourceBodies[source.Code] = body
	}
	retrievedAt := time.Now().UTC().Format(time.RFC3339Nano)
	if err := ingest.WriteOutputWithSources(*outputDir, cfg.Version, retrievedAt, cfg.Sources, passages, sourceBodies); err != nil {
		return fmt.Errorf("write corpus output: %w", err)
	}
	_, err = fmt.Fprintf(out, "wrote %d documents to %s\n", len(cfg.Sources), *outputDir)
	return err
}

func validVersion(value string) bool {
	parts := strings.Split(value, ".")
	if len(parts) != 2 || len(parts[0]) != 4 || parts[1] == "" {
		return false
	}
	for _, part := range parts {
		for _, r := range part {
			if r < '0' || r > '9' {
				return false
			}
		}
	}
	return true
}
