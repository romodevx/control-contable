package main

import (
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/url"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

// The comp actions (ADR-0019 D10).
type action string

const (
	actionGrant  action = "grant"
	actionRevoke action = "revoke"
	actionList   action = "list"
)

const (
	// maxCompDays bounds a dated comp (ADR-0019 D10: at most 365 days ahead).
	maxCompDays = 365
	// minReason and maxReason are the audit trigger's reason bounds (characters).
	minReason = 3
	maxReason = 200
)

// command is one validated invocation.
type command struct {
	action action
	user   string     // canonical lower-case uuid; empty for list
	until  *time.Time // grant: exclusive end; nil is open-ended (-forever)
	reason string     // grant / revoke; never logged
	apply  bool       // false: dry run, nothing is written
}

// target is where the command runs: APP_ENV and whether the DSN names this machine.
type target struct {
	env      config.Environment
	loopback bool
}

// isLocal reports a developer's own database: dev on a loopback or socket host.
// Anything else (a shared dev database, staging or production even through the
// Cloud SQL Auth Proxy on loopback) needs the typed -confirm to write.
func (t target) isLocal() bool { return t.env == config.EnvDev && t.loopback }

// targetOf classifies dsn (URL or keyword form) for env.
func targetOf(env config.Environment, dsn string) target {
	return target{env: env, loopback: isLoopbackHost(dsnHost(dsn))}
}

func dsnHost(dsn string) string {
	if strings.HasPrefix(dsn, "postgres://") || strings.HasPrefix(dsn, "postgresql://") {
		u, err := url.Parse(dsn)
		if err != nil {
			return "unparsable"
		}
		if host := u.Hostname(); host != "" {
			return host
		}
		return u.Query().Get("host")
	}
	for _, field := range strings.Fields(dsn) {
		if key, value, ok := strings.Cut(field, "="); ok && key == "host" {
			return strings.Trim(value, "'")
		}
	}
	return ""
}

// isLoopbackHost: no host (libpq's default socket), a socket directory, localhost or
// a loopback address.
func isLoopbackHost(host string) bool {
	if host == "" || strings.HasPrefix(host, "/") || host == "localhost" {
		return true
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}

// parseCommand parses args (action first, then flags) and applies the production
// guard (ADR-0019 D10). The reason never appears in an error.
func parseCommand(args []string, tgt target, now time.Time, errOut io.Writer) (command, error) {
	if len(args) == 0 {
		return command{}, errors.New("usage: comp grant|revoke|list [flags]")
	}
	act := action(args[0])
	if act != actionGrant && act != actionRevoke && act != actionList {
		return command{}, fmt.Errorf("unknown action %q: want grant, revoke or list", args[0])
	}
	flags := flag.NewFlagSet("comp "+args[0], flag.ContinueOnError)
	flags.SetOutput(errOut)
	user := flags.String("user", "", "the user's id (uuid)")
	until := flags.String("until", "", "last day of the comp, YYYY-MM-DD (UTC, inclusive; at most 365 days ahead)")
	forever := flags.Bool("forever", false, "open-ended comp (outside dev also needs -confirm-forever)")
	reason := flags.String("reason", "", "why (3-200 characters; audited, never logged)")
	apply := flags.Bool("apply", false, "write (default: dry run, nothing is written)")
	confirm := flags.String("confirm", "", "the target environment, typed exactly; required to write outside a local dev database")
	confirmForever := flags.String("confirm-forever", "", "the user's id again; required for -forever outside dev")
	if err := flags.Parse(args[1:]); err != nil {
		return command{}, err
	}
	if flags.NArg() > 0 {
		return command{}, fmt.Errorf("unexpected arguments: %v", flags.Args())
	}
	in := rawCommand{
		action: act, user: *user, until: *until, forever: *forever, reason: *reason, apply: *apply,
		confirm: *confirm, confirmForever: *confirmForever,
	}
	return in.validate(tgt, now)
}

// rawCommand is the parsed flags before validation.
type rawCommand struct {
	action                  action
	user, until, reason     string
	forever, apply          bool
	confirm, confirmForever string
}

func (in rawCommand) validate(tgt target, now time.Time) (command, error) {
	if err := in.checkConfirm(tgt); err != nil {
		return command{}, err
	}
	if in.action == actionList {
		if in.user != "" || in.until != "" || in.forever || in.reason != "" || in.confirmForever != "" {
			return command{}, errors.New("list takes no -user, -until, -forever, -reason or -confirm-forever")
		}
		return command{action: actionList}, nil
	}
	user, err := canonicalUser(in.user)
	if err != nil {
		return command{}, err
	}
	if err := checkReason(in.reason); err != nil {
		return command{}, err
	}
	cmd := command{action: in.action, user: user, reason: in.reason, apply: in.apply}
	if in.action == actionRevoke {
		if in.until != "" || in.forever || in.confirmForever != "" {
			return command{}, errors.New("revoke takes no -until, -forever or -confirm-forever")
		}
		return cmd, nil
	}
	cmd.until, err = in.grantEnd(user, tgt, now)
	return cmd, err
}

// checkConfirm: writing outside a local dev database needs -confirm equal to
// APP_ENV; a -confirm that does not match refuses anywhere.
func (in rawCommand) checkConfirm(tgt target) error {
	if in.confirm != "" && in.confirm != string(tgt.env) {
		return fmt.Errorf("-confirm=%q does not match the target environment %q", in.confirm, tgt.env)
	}
	if in.apply && !tgt.isLocal() && in.confirm == "" {
		return fmt.Errorf("writing to %s (not a local dev database) needs -confirm=%s", tgt.env, tgt.env)
	}
	return nil
}

// grantEnd is the grant's exclusive end: the day after -until at 00:00 UTC, or nil
// for -forever (outside dev only with -confirm-forever naming the same user).
func (in rawCommand) grantEnd(user string, tgt target, now time.Time) (*time.Time, error) {
	if in.forever == (in.until != "") {
		return nil, errors.New("grant needs exactly one of -until or -forever")
	}
	if in.forever {
		if tgt.env != config.EnvDev && !strings.EqualFold(in.confirmForever, user) {
			return nil, fmt.Errorf("-forever in %s needs -confirm-forever=<the same user id>", tgt.env)
		}
		return nil, nil //nolint:nilnil // nil end is the open-ended comp
	}
	if in.confirmForever != "" {
		return nil, errors.New("-confirm-forever goes with -forever only")
	}
	day, err := time.Parse(time.DateOnly, in.until)
	if err != nil {
		return nil, errors.New("-until must be a date, YYYY-MM-DD")
	}
	end := day.AddDate(0, 0, 1)
	if !end.After(now) {
		return nil, errors.New("-until must be today or a future day")
	}
	if end.After(now.AddDate(0, 0, maxCompDays)) {
		return nil, fmt.Errorf("-until must be at most %d days ahead", maxCompDays)
	}
	return &end, nil
}

func canonicalUser(raw string) (string, error) {
	if raw == "" {
		return "", errors.New("-user is required")
	}
	id, err := uuid.Parse(raw)
	if err != nil || len(raw) != len(id.String()) {
		return "", errors.New("-user must be a uuid")
	}
	return id.String(), nil
}

func checkReason(reason string) error {
	n := utf8.RuneCountInString(strings.TrimSpace(reason))
	if n < minReason || utf8.RuneCountInString(reason) > maxReason {
		return fmt.Errorf("-reason is required: %d-%d characters", minReason, maxReason)
	}
	return nil
}
