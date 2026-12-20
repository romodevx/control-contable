package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"text/tabwriter"
	"time"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
)

const (
	// roleCheckTimeout bounds the login's privilege check.
	roleCheckTimeout = 10 * time.Second
	// compAdminRole is the NOLOGIN role every comp statement runs as.
	compAdminRole = "cc_comp_admin"
	// eventChanged is the comp log line (M7-4.5).
	eventChanged = "comp_entitlement_changed"
	// sqlStateForeignKey is a grant naming no user.
	sqlStateForeignKey = "23503"
)

// auditContext names the user, the audit source and the reason for this transaction
// only (SET LOCAL; the audit trigger reads them), and returns the operator: the
// login's session_user, which SET ROLE does not change.
const auditContext = `SELECT set_config('app.current_user_id', $1, true),
  set_config('app.audit_source', 'comp_cli', true),
  set_config('app.audit_reason', $2, true),
  session_user::text`

// grantSQL creates the comp or moves its end; starts_at is kept on an update.
const grantSQL = `INSERT INTO entitlements (user_id, kind, source, starts_at, ends_at)
VALUES ($1::uuid, 'comp', 'admin', now(), $2)
ON CONFLICT (user_id, kind) DO UPDATE SET ends_at = EXCLUDED.ends_at
RETURNING (xmax = 0)`

const revokeSQL = `DELETE FROM entitlements WHERE user_id = $1::uuid AND kind = 'comp'`

// listSQL is every user's comp from the audit trail (the comp policy shows
// cc_comp_admin one user's row only; the audit is readable whole): each user's last
// comp entry unless it is a revocation, open-ended first, then by end; a dated comp
// past its end is listed as expired. O(n log n) over the comp audit rows.
const listSQL = `SELECT user_id::text, until, operator, at FROM (
  SELECT DISTINCT ON (user_id) user_id, action, until, operator, at
  FROM entitlement_audit WHERE kind = 'comp' ORDER BY user_id, at DESC, id DESC
) last WHERE action <> 'revoked'
ORDER BY until IS NOT NULL, until, user_id`

var (
	errNoComp = errors.New("the user has no comp to revoke")
	errNoUser = errors.New("no user with that id")
)

// targetSQL reads the database's environment marker row (cc_comp_admin is its only
// reader) and the operator login.
const targetSQL = `SELECT coalesce((SELECT environment FROM deployment_marker), ''), session_user::text`

// auditIDSQL finds this transaction's audit row: at is the transaction's now() and
// the operator its session_user, so a concurrent commit never matches.
const auditIDSQL = `SELECT id::text FROM entitlement_audit
WHERE user_id = $1::uuid AND kind = 'comp' AND at = now() AND operator = session_user
ORDER BY id DESC LIMIT 1`

// comper runs one validated command.
type comper struct {
	db     *sql.DB
	env    string // the database's environment, set by run
	out    io.Writer
	logger *slog.Logger
}

func (c comper) dryRun(cmd command) error {
	_, err := fmt.Fprintf(c.out, "dry run: would %s comp for user %s%s in %s; nothing written (add -apply to write)\n",
		cmd.action, cmd.user, untilText(cmd), c.env)
	return err
}

// target reads the marker row as cc_comp_admin in a read-only transaction.
func (c comper) target(ctx context.Context, loopback bool) (target, error) {
	tgt := target{loopback: loopback}
	tx, err := c.db.BeginTx(ctx, &sql.TxOptions{ReadOnly: true})
	if err != nil {
		return tgt, fmt.Errorf("read the database's environment: %w", err)
	}
	defer func() { _ = tx.Rollback() }()
	if _, err := tx.ExecContext(ctx, `SET LOCAL ROLE `+compAdminRole); err != nil {
		return tgt, fmt.Errorf("read the database's environment: %w", err)
	}
	if err := tx.QueryRowContext(ctx, targetSQL).Scan(&tgt.marker, &tgt.operator); err != nil {
		return tgt, fmt.Errorf("read the database's environment: %w", err)
	}
	return tgt, nil
}

// run checks the login, reads the database's environment, applies the typed
// confirmations against it, then lists, prints the dry run or writes.
func (c comper) run(ctx context.Context, cmd command, loopback bool) error {
	checkCtx, cancel := context.WithTimeout(ctx, roleCheckTimeout)
	defer cancel()
	if err := pgdb.CheckRuntimeRole(checkCtx, c.db); err != nil {
		return fmt.Errorf("refusing to run: the operator login's database role: %w", err)
	}
	tgt, err := c.target(checkCtx, loopback)
	if err != nil {
		return err
	}
	env, err := cmd.authorize(tgt)
	if err != nil {
		return err
	}
	c.env = env
	switch {
	case cmd.action == actionList:
		return c.list(ctx)
	case !cmd.apply:
		return c.dryRun(cmd)
	default:
		return c.write(ctx, cmd)
	}
}

// write grants or revokes in one transaction: the audit row commits with it.
func (c comper) write(ctx context.Context, cmd command) (err error) {
	tx, err := c.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return fmt.Errorf("begin: %w", err)
	}
	defer func() {
		if err != nil {
			err = errors.Join(err, ignoreDone(tx.Rollback()))
		}
	}()
	if _, err := tx.ExecContext(ctx, `SET LOCAL ROLE `+compAdminRole); err != nil {
		return fmt.Errorf("enter %s: %w", compAdminRole, err)
	}
	var userSetting, sourceSetting, reasonSetting, operator string
	if err := tx.QueryRowContext(ctx, auditContext, cmd.user, cmd.reason).
		Scan(&userSetting, &sourceSetting, &reasonSetting, &operator); err != nil {
		return fmt.Errorf("set the audit context: %w", err)
	}
	change, err := c.change(ctx, tx, cmd)
	if err != nil {
		return err
	}
	var auditID string
	if err := tx.QueryRowContext(ctx, auditIDSQL, cmd.user).Scan(&auditID); err != nil {
		return fmt.Errorf("read the audit row: %w", err)
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit: %w", err)
	}
	// The operation and the audit row only: the row holds the user, operator and
	// reason behind RLS; no user id, hash or reason reaches a log.
	c.logger.InfoContext(ctx, eventChanged, slog.String("event", eventChanged), slog.String("action", change),
		slog.String("audit_id", auditID))
	_, err = fmt.Fprintf(c.out, "%s comp for user %s%s in %s (operator %s, audit %s)\n",
		change, cmd.user, untilText(cmd), c.env, operator, auditID)
	return err
}

// change runs the statement and names the audit action it produced.
func (c comper) change(ctx context.Context, tx *sql.Tx, cmd command) (string, error) {
	if cmd.action == actionRevoke {
		res, err := tx.ExecContext(ctx, revokeSQL, cmd.user)
		if err != nil {
			return "", fmt.Errorf("revoke: %w", err)
		}
		if n, err := res.RowsAffected(); err != nil || n == 0 {
			return "", errors.Join(errNoComp, err)
		}
		return "revoked", nil
	}
	var inserted bool
	err := tx.QueryRowContext(ctx, grantSQL, cmd.user, cmd.until).Scan(&inserted)
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == sqlStateForeignKey {
		return "", errNoUser
	}
	if err != nil {
		return "", fmt.Errorf("grant: %w", err)
	}
	if inserted {
		return "granted", nil
	}
	return "updated", nil
}

func (c comper) list(ctx context.Context) error {
	tx, err := c.db.BeginTx(ctx, &sql.TxOptions{ReadOnly: true})
	if err != nil {
		return fmt.Errorf("begin: %w", err)
	}
	defer func() { _ = tx.Rollback() }()
	if _, err := tx.ExecContext(ctx, `SET LOCAL ROLE `+compAdminRole); err != nil {
		return fmt.Errorf("enter %s: %w", compAdminRole, err)
	}
	var now time.Time
	if err := tx.QueryRowContext(ctx, `SELECT now()`).Scan(&now); err != nil {
		return fmt.Errorf("list: %w", err)
	}
	rows, err := tx.QueryContext(ctx, listSQL)
	if err != nil {
		return fmt.Errorf("list: %w", err)
	}
	defer func() { _ = rows.Close() }()
	w := tabwriter.NewWriter(c.out, 0, 0, 2, ' ', 0)
	_, _ = fmt.Fprintln(w, "USER\tUNTIL\tSTATUS\tOPERATOR\tSINCE")
	for rows.Next() {
		var user, operator string
		var until sql.NullTime
		var at time.Time
		if err := rows.Scan(&user, &until, &operator, &at); err != nil {
			return fmt.Errorf("list: %w", err)
		}
		end, status := "forever", "active"
		if until.Valid {
			end = until.Time.UTC().Format(time.RFC3339)
			if !until.Time.After(now) {
				status = "expired"
			}
		}
		_, _ = fmt.Fprintf(w, "%s\t%s\t%s\t%s\t%s\n", user, end, status, operator, at.UTC().Format(time.RFC3339))
	}
	if err := rows.Err(); err != nil {
		return fmt.Errorf("list: %w", err)
	}
	return w.Flush()
}

func untilText(cmd command) string {
	switch {
	case cmd.action != actionGrant:
		return ""
	case cmd.until == nil:
		return " forever"
	default:
		return " until " + cmd.until.UTC().Format(time.RFC3339)
	}
}

// ignoreDone drops the rollback error of a transaction that already ended.
func ignoreDone(err error) error {
	if errors.Is(err, sql.ErrTxDone) {
		return nil
	}
	return err
}
