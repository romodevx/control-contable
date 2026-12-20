// Command comp grants, revokes and lists comped (complimentary pro) entitlements:
// demos, QA, App Review and support goodwill (ADR-0019 D10, M7-4.3).
//
//	comp grant  -user <uuid> (-until YYYY-MM-DD | -forever) -reason <text> [-apply] [-confirm <env>] [-confirm-forever <uuid>]
//	comp revoke -user <uuid> -reason <text> [-apply] [-confirm <env>]
//	comp list
//
// It connects as the operator's own login (COMP_DATABASE_URL: a Cloud SQL IAM
// database user through the Auth Proxy in shared environments; cc_comp_operator
// locally) and acts through SET ROLE cc_comp_admin, whose policy admits only the
// named user's comp row. The operator recorded in entitlement_audit is that login's
// session_user, never a flag or $USER. Grant and revoke are a dry run unless -apply;
// writing anywhere but a local dev database needs -confirm=<APP_ENV> typed exactly;
// -forever outside dev needs -confirm-forever=<the same user id>. The reason goes to
// the audit row through app.audit_reason in the same transaction and is never
// logged; the log line carries the keyed user hash, never the id. Runbook:
// docs/runbooks/subscriptions.md.
package main

import (
	"context"
	"fmt"
	"io"
	"os"
	"os/signal"
	"syscall"
	"time"

	_ "github.com/jackc/pgx/v5/stdlib" // registers the "pgx" database/sql driver

	subscriptionscore "github.com/romodevx/control-contable/backend/cmd/internal/subscriptions"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/logging"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
)

const (
	envDatabaseURL = "COMP_DATABASE_URL"
	envPepper      = "PUSH_TOKEN_INDEX_PEPPER"
)

func main() {
	if err := runUntilSignal(); err != nil {
		fmt.Fprintln(os.Stderr, "comp:", err)
		os.Exit(1)
	}
}

// runUntilSignal runs the command; SIGINT/SIGTERM cancels it (the transaction rolls back).
func runUntilSignal() error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	return run(ctx, os.Args[1:], os.LookupEnv, os.Stdout, os.Stderr)
}

// run reads the target from the environment, validates args against it and runs
// the command, printing results on out and logs on logOut.
func run(ctx context.Context, args []string, lookup config.Lookup, out, logOut io.Writer) error {
	env, err := config.ParseEnvironment(lookup)
	if err != nil {
		return err
	}
	dsn, ok := lookup(envDatabaseURL)
	if !ok || dsn == "" {
		return fmt.Errorf("%s is required: the operator's own database login", envDatabaseURL)
	}
	tgt := targetOf(env, dsn)
	cmd, err := parseCommand(args, tgt, time.Now().UTC(), logOut)
	if err != nil {
		return err
	}
	if !tgt.loopback {
		if err := config.RequireVerifiedDatabaseTLS(env, envDatabaseURL, config.NewSecret(dsn)); err != nil {
			return err
		}
	}
	pepper, _ := lookup(envPepper)
	hasher, err := subscriptionscore.NewUserHasher(env, config.NewSecret(pepper))
	if err != nil {
		return fmt.Errorf("%s: %w", envPepper, err)
	}
	c := comper{env: env, hasher: hasher, out: out, logger: logging.New(logOut, nil)}
	if !cmd.apply && cmd.action != actionList {
		return c.dryRun(cmd)
	}
	pool, err := pgdb.Open(dsn)
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer func() { _ = pool.Close() }()
	c.db = pool
	return c.run(ctx, cmd)
}
