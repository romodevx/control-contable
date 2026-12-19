// Command activityload manages reviewed, versioned economic activity catalog datasets.
//
// It needs APP_ENV and DATABASE_URL_OWNER. In staging and production a write
// (load, approve, activate, retire) is refused without -confirm-production and
// prints its target host/database first; read-only commands need no flag
// (cmd/internal/ownerdb).
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"strings"

	"github.com/romodevx/control-contable/backend/cmd/internal/ownerdb"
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
		return errors.New("usage: activityload load|diff -dir <dataset> | approve|activate|retire|verify -version YYYY.N [-confirm-production] (APP_ENV and DATABASE_URL_OWNER set)")
	}
	action := args[0]
	fs := flag.NewFlagSet("activityload "+action, flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	dir := fs.String("dir", "", "reviewed dataset directory")
	version := fs.String("version", "", "catalog version YYYY.N")
	cpa := fs.String("cpa-reference", "", "CPA approval reference")
	digest := fs.String("content-digest", "", "digest reviewed by the CPA")
	dry := fs.Bool("dry-run", false, "validate and print a deterministic diff summary without writing")
	confirmProduction := fs.Bool(ownerdb.ConfirmFlag, false, "required for load, approve, activate and retire when APP_ENV is staging or production")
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
		access := ownerdb.Write
		if action == "diff" || *dry {
			access = ownerdb.Read
		}
		db, err := ownerdb.Open(ctx, lookup, access, *confirmProduction, out)
		if err != nil {
			return err
		}
		defer db.Close()
		data, err := filesystem.ReadDataset(*dir)
		if err != nil {
			return err
		}
		contentDigest, err := loader.ContentDigest(data)
		if err != nil {
			return err
		}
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
	access := ownerdb.Write
	if action == "verify" {
		access = ownerdb.Read
	}
	db, err := ownerdb.Open(ctx, lookup, access, *confirmProduction, out)
	if err != nil {
		return err
	}
	defer db.Close()
	return postgres.Lifecycle(ctx, db, action, *version, *cpa, *digest)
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
