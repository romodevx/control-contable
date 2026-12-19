// Command rulerefs regenerates the article-level CPA review seed from the migrated catalog.
package main

import (
	"context"
	"database/sql"
	"flag"
	"fmt"
	"os"

	_ "github.com/jackc/pgx/v5/stdlib"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/refs"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

func main() {
	if err := run(context.Background(), os.Args[1:], os.LookupEnv); err != nil {
		fmt.Fprintln(os.Stderr, "rulerefs:", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string, lookup config.Lookup) error {
	flags := flag.NewFlagSet("rulerefs", flag.ContinueOnError)
	output := flags.String("output", "internal/legalcorpus/refs/rule_refs.json", "seed output path")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 {
		return fmt.Errorf("unexpected positional arguments")
	}
	dsn, err := config.NewEnvSecrets(lookup).Secret(ctx, "DATABASE_URL_OWNER")
	if err != nil {
		return fmt.Errorf("DATABASE_URL_OWNER: %w", err)
	}
	db, err := sql.Open("pgx", dsn.Reveal())
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer db.Close()
	seed, err := refs.GenerateCatalog(ctx, db)
	if err != nil {
		return err
	}
	file, err := os.Create(*output)
	if err != nil {
		return fmt.Errorf("create seed %s: %w", *output, err)
	}
	if err := refs.Encode(file, seed); err != nil {
		_ = file.Close()
		return err
	}
	if err := file.Close(); err != nil {
		return fmt.Errorf("close seed %s: %w", *output, err)
	}
	return nil
}
