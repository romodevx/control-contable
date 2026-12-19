// Package ownerdb opens the owner connection of the corpus and catalog CLIs
// (cmd/corpusload, cmd/activityload) behind the same environment guard as
// cmd/migrate: APP_ENV is required and, outside dev, the connection must verify
// the server certificate (REL-09 F3). On top of that, a write (load, approve,
// activate, retire) in staging or production needs an explicit
// -confirm-production flag, because activate and retire cannot be undone and
// the owner DSN in the shell decides which database they hit (LG security M-1).
package ownerdb

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"io"

	"github.com/jackc/pgx/v5/pgconn"
	_ "github.com/jackc/pgx/v5/stdlib" // registers the "pgx" database/sql driver

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

// SecretName names the owner connection string the CLIs read.
const SecretName = "DATABASE_URL_OWNER" //nolint:gosec // G101: secret name, not a credential

// ConfirmFlag is the flag a write in staging or production must carry.
const ConfirmFlag = "confirm-production"

// Access says whether a command writes.
type Access int

const (
	// Read is a read-only command (diff, dry run, verify): allowed everywhere.
	Read Access = iota
	// Write changes the shared database: confirmed outside dev.
	Write
)

// ErrWriteNeedsConfirmation refuses an unconfirmed write in staging or production.
var ErrWriteNeedsConfirmation = errors.New("writes in staging and production need -" + ConfirmFlag)

// Open applies the guard and opens the owner database. A write also prints its
// target host and database (never the credentials) on out before returning.
// Nothing is dialed until the first query.
func Open(ctx context.Context, lookup config.Lookup, access Access, confirmed bool, out io.Writer) (*sql.DB, error) {
	env, err := config.ParseEnvironment(lookup)
	if err != nil {
		return nil, err
	}
	if access == Write && env != config.EnvDev && !confirmed {
		return nil, fmt.Errorf("APP_ENV=%s: %w", env, ErrWriteNeedsConfirmation)
	}
	dsn, err := config.NewEnvSecrets(lookup).Secret(ctx, SecretName)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", SecretName, err)
	}
	if err := config.RequireVerifiedDatabaseTLS(env, SecretName, dsn); err != nil {
		return nil, err
	}
	if access == Write {
		if err := printTarget(out, env, dsn); err != nil {
			return nil, err
		}
	}
	db, err := sql.Open("pgx", dsn.Reveal())
	if err != nil {
		return nil, fmt.Errorf("open database: %w", err)
	}
	return db, nil
}

// printTarget writes host:port/database; a DSN pgconn cannot parse is reported
// without echoing it.
func printTarget(out io.Writer, env config.Environment, dsn config.Secret) error {
	cfg, err := pgconn.ParseConfig(dsn.Reveal())
	if err != nil {
		return fmt.Errorf("%s: unparsable connection string", SecretName)
	}
	_, err = fmt.Fprintf(out, "target: %s:%d/%s (APP_ENV=%s)\n", cfg.Host, cfg.Port, cfg.Database, env)
	return err
}
