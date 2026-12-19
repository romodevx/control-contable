// Command activityload manages reviewed, versioned economic activity catalog datasets.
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

	"github.com/romodevx/control-contable/backend/internal/activitycatalog/adapter/filesystem"
	"github.com/romodevx/control-contable/backend/internal/activitycatalog/adapter/postgres"
	"github.com/romodevx/control-contable/backend/internal/activitycatalog/loader"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

func main() {
	if err := run(context.Background(), os.Args[1:], os.LookupEnv, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, "activityload:", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string, lookup config.Lookup, out io.Writer) error {
	if len(args) == 0 {
		return errors.New("usage: activityload load|diff -dir <dataset> | approve|activate|retire|verify -version YYYY.N")
	}
	action := args[0]
	fs := flag.NewFlagSet("activityload "+action, flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	dir := fs.String("dir", "", "reviewed dataset directory")
	version := fs.String("version", "", "catalog version YYYY.N")
	cpa := fs.String("cpa-reference", "", "CPA approval reference")
	digest := fs.String("content-digest", "", "digest reviewed by the CPA")
	dry := fs.Bool("dry-run", false, "validate and print a deterministic diff summary without writing")
	if err := fs.Parse(args[1:]); err != nil {
		return err
	}
	if fs.NArg() != 0 {
		return errors.New("unexpected positional arguments")
	}
	if action == "load" || action == "diff" {
		if strings.TrimSpace(*dir) == "" {
			return errors.New("-dir is required")
		}
		if *version != "" || *cpa != "" || *digest != "" {
			return errors.New("lifecycle options are not supported for load or diff")
		}
		data, err := filesystem.ReadDataset(*dir)
		if err != nil {
			return err
		}
		contentDigest, err := loader.ContentDigest(data)
		if err != nil {
			return err
		}
		db, err := openDB(ctx, lookup)
		if err != nil {
			return err
		}
		defer db.Close()
		if action == "diff" || *dry {
			diff, err := postgres.Diff(ctx, db, data)
			if err != nil {
				return err
			}
			return printDatasetSummary(out, data, contentDigest, diff)
		}
		return postgres.Load(ctx, db, data)
	}
	if *dir != "" || *dry {
		return errors.New("-dir and -dry-run are supported only for load or diff")
	}
	if *version == "" {
		return errors.New("-version is required")
	}
	if action == "approve" {
		if err := loader.ValidateCPAReference(*cpa); err != nil {
			return err
		}
		if len(*digest) != 64 || strings.Trim(*digest, "0123456789abcdef") != "" {
			return errors.New("-content-digest must be 64 lowercase hexadecimal characters")
		}
	} else if *cpa != "" || *digest != "" {
		return errors.New("CPA options are supported only for approve")
	}
	db, err := openDB(ctx, lookup)
	if err != nil {
		return err
	}
	defer db.Close()
	return postgres.Lifecycle(ctx, db, action, *version, *cpa, *digest)
}

func openDB(ctx context.Context, lookup config.Lookup) (*sql.DB, error) {
	const ownerDatabaseSecret = "DATABASE_URL_OWNER" //nolint:gosec // G101: secret name, not a credential
	dsn, err := config.NewEnvSecrets(lookup).Secret(ctx, ownerDatabaseSecret)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", ownerDatabaseSecret, err)
	}
	db, err := sql.Open("pgx", dsn.Reveal())
	if err != nil {
		return nil, fmt.Errorf("open database: %w", err)
	}
	return db, nil
}

func printDatasetSummary(out io.Writer, d loader.Dataset, digest string, diff loader.Diff) error {
	if _, err := fmt.Fprintf(out, "version: %s\ncontent digest: %s\nactivities: %d\nhints: %d\nsource: %s\n", d.Manifest.Version, digest, len(d.Activities), len(d.Hints), d.Manifest.SourceDescription); err != nil {
		return err
	}
	for _, group := range []struct {
		name  string
		codes []string
	}{{"activities added", diff.Added}, {"activities removed", diff.Removed}, {"activities changed", diff.Changed}, {"hints added", diff.HintsAdded}, {"hints removed", diff.HintsRemoved}, {"hints changed", diff.HintsChanged}} {
		if _, err := fmt.Fprintf(out, "%s (%d):\n", group.name, len(group.codes)); err != nil {
			return err
		}
		for _, code := range group.codes {
			if _, err := fmt.Fprintln(out, code); err != nil {
				return err
			}
		}
	}
	return nil
}
