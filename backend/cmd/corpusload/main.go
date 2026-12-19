// Command corpusload loads a reviewed legal corpus draft and runs owner-only lifecycle steps.
package main

import (
	"context"
	"database/sql"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"strings"

	_ "github.com/jackc/pgx/v5/stdlib"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/adapter/filesystem"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/adapter/postgres"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/loader"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

func main() {
	if err := run(context.Background(), os.Args[1:], os.LookupEnv, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, "corpusload:", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string, lookup config.Lookup, out io.Writer) error {
	if len(args) == 0 {
		return errors.New("usage: corpusload load -dir <ingest-output> [-dry-run] | approve|activate|retire|verify-refs -version YYYY.N")
	}
	cmd := args[0]
	const ownerDatabaseSecret = "DATABASE_URL_OWNER" //nolint:gosec // G101: secret name, not a credential
	fs := flag.NewFlagSet("corpusload "+cmd, flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	dir := fs.String("dir", "", "directory containing manifest.json, source snapshots and passage JSONL")
	version := fs.String("version", "", "corpus version YYYY.N")
	cpa := fs.String("cpa-reference", "", "CPA approval reference")
	contentDigest := fs.String("content-digest", "", "canonical content digest signed by the CPA")
	dry := fs.Bool("dry-run", false, "print passage diff against active version without writing")
	allowLowConfidence := fs.Bool("allow-low-confidence", false, "allow CPA approval of low-confidence rule refs")
	if err := fs.Parse(args[1:]); err != nil {
		return err
	}
	if fs.NArg() != 0 {
		return errors.New("unexpected positional arguments")
	}
	if *allowLowConfidence && cmd != "approve" {
		return errors.New("-allow-low-confidence is supported only for approve")
	}
	if *contentDigest != "" && cmd != "approve" {
		return errors.New("-content-digest is supported only for approve")
	}
	if cmd == "approve" {
		if err := postgres.ValidateCPAReference(*cpa); err != nil {
			return err
		}
		if len(*contentDigest) != 64 || strings.Trim(*contentDigest, "0123456789abcdef") != "" {
			return errors.New("-content-digest is required and must be 64 lowercase hexadecimal characters")
		}
	}
	if *dry && cmd != "load" {
		return errors.New("-dry-run is supported only for load")
	}
	if cmd == "verify-refs" && (*dir != "" || *cpa != "") {
		return errors.New("-dir and -cpa-reference are not supported for verify-refs")
	}
	if cmd == "load" {
		if strings.TrimSpace(*dir) == "" {
			return errors.New("-dir is required")
		}
	} else if *version == "" {
		return errors.New("-version is required")
	}
	var data loader.Dataset
	var err error
	if cmd == "load" {
		data, err = filesystem.ReadDataset(*dir)
		if err != nil {
			return err
		}
	}
	dsn, err := config.NewEnvSecrets(lookup).Secret(ctx, ownerDatabaseSecret)
	if err != nil {
		return fmt.Errorf("%s: %w", ownerDatabaseSecret, err)
	}
	db, err := sql.Open("pgx", dsn.Reveal())
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer db.Close()
	if cmd == "load" {
		if *dry {
			diff, err := postgres.CompareActive(ctx, db, data)
			if err != nil {
				return err
			}
			digest, err := loader.ContentDigest(data)
			if err != nil {
				return fmt.Errorf("compute corpus content digest: %w", err)
			}
			return printDryRun(out, digest, diff)
		}
		return postgres.Load(ctx, db, data)
	}
	if cmd == "verify-refs" {
		return runVerifyRefs(ctx, out, *version, func(ctx context.Context, version string) ([]string, error) {
			return postgres.VerifyRefs(ctx, db, version)
		})
	}
	if *allowLowConfidence {
		if _, err := fmt.Fprintln(out, "allow-low-confidence enabled for corpus approval"); err != nil {
			return err
		}
	}
	return postgres.Lifecycle(ctx, db, cmd, *version, *cpa, postgres.LifecycleOptions{AllowLowConfidence: *allowLowConfidence, ContentDigest: *contentDigest})
}

func printDryRun(out io.Writer, digest string, diff loader.Diff) error {
	if _, err := fmt.Fprintf(out, "content digest: %s\n", digest); err != nil {
		return err
	}
	return printDiff(out, diff)
}

func printDiff(out io.Writer, d loader.Diff) error {
	for _, item := range []struct {
		name string
		keys []string
	}{{"added", d.Added}, {"removed", d.Removed}, {"changed", d.Changed}, {"rule refs added", d.RefsAdded}, {"rule refs removed", d.RefsRemoved}} {
		if _, err := fmt.Fprintf(out, "%s (%d):\n", item.name, len(item.keys)); err != nil {
			return err
		}
		for _, key := range item.keys {
			if _, err := fmt.Fprintln(out, key); err != nil {
				return err
			}
		}
	}
	return nil
}

func printUnresolved(out io.Writer, keys []string) error {
	if _, err := fmt.Fprintf(out, "unresolved refs (%d):\n", len(keys)); err != nil {
		return err
	}
	for _, key := range keys {
		if _, err := fmt.Fprintln(out, key); err != nil {
			return err
		}
	}
	return nil
}

func reportUnresolved(out io.Writer, keys []string) error {
	if err := printUnresolved(out, keys); err != nil {
		return err
	}
	if len(keys) > 0 {
		return fmt.Errorf("%d unresolved legal references", len(keys))
	}
	return nil
}

func runVerifyRefs(ctx context.Context, out io.Writer, version string, verify func(context.Context, string) ([]string, error)) error {
	keys, err := verify(ctx, version)
	if err != nil {
		return err
	}
	return reportUnresolved(out, keys)
}
