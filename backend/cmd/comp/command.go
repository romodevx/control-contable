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

// Database deployment markers (the deployment_marker row, written per database by
// cc_owner): "local" is the compose stack, "dev" the shared dev database.
const (
	markerLocal = "local"
	markerDev   = "dev"
)

// localOperator is the compose stack's operator login (roles.sql); shared
// environments only have IAM operator logins.
const localOperator = "cc_comp_operator"

// command is one parsed invocation.
type command struct {
	action action
	user   string     // canonical lower-case uuid; empty for list
	until  *time.Time // grant: exclusive end; nil is open-ended (-forever)
	reason string     // grant / revoke; never logged
	apply  bool       // false: dry run, nothing is written
	// confirm and confirmForever are the typed confirmations, checked against the
	// database's environment by authorize.
	confirm, confirmForever string
}

// target is the database the command runs against, as the database itself says:
// its deployment_marker row, never the operator's APP_ENV (security review M7-4 R1,
// R3: the Auth Proxy listens on loopback, so neither the DSN nor a laptop variable
// tells a local database from production). Only cc_owner writes the row, so no
// session can override it.
type target struct {
	marker   string // deployment_marker.environment; "" when the row is missing
	operator string // session_user
	loopback bool   // the DSN names this machine
}

// compose reports the compose stack's own operator login on this machine.
func (t target) compose() bool { return t.loopback && t.operator == localOperator }

// environment is the marker, or "local" for an unmarked compose database (the local
// operator login over loopback); any other unmarked database is refused.
func (t target) environment() (string, error) {
	if t.marker != "" {
		return t.marker, nil
	}
	if t.compose() {
		return markerLocal, nil
	}
	return "", errors.New("the database has no deployment_marker row: refusing (cc_owner sets it; runbooks/subscriptions.md)")
}

// authorize applies the typed confirmations against the database's environment and
// returns it: writing anywhere but local, or dev on the compose stack, needs
// -confirm=<environment> (a shared dev database through the proxy needs -confirm=dev);
// a -confirm that does not match refuses everywhere; -forever outside local and dev
// needs -confirm-forever=<the same user id>.
func (c command) authorize(t target) (string, error) {
	env, err := t.environment()
	if err != nil {
		return "", err
	}
	if c.confirm != "" && c.confirm != env {
		return "", fmt.Errorf("-confirm=%q does not match the database's environment %q", c.confirm, env)
	}
	unconfirmed := env == markerLocal || (env == markerDev && t.compose())
	if c.apply && !unconfirmed && c.confirm == "" {
		return "", fmt.Errorf("writing to the %s database needs -confirm=%s", env, env)
	}
	lenientForever := env == markerLocal || env == markerDev
	if c.action == actionGrant && c.until == nil && !lenientForever && !strings.EqualFold(c.confirmForever, c.user) {
		return "", fmt.Errorf("-forever on the %s database needs -confirm-forever=<the same user id>", env)
	}
	return env, nil
}

// parseCommand parses and checks args (action first, then flags); the environment
// guard runs once connected (command.authorize). The reason never appears in an error.
func parseCommand(args []string, now time.Time, errOut io.Writer) (command, error) {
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
	forever := flags.Bool("forever", false, "open-ended comp (outside local and dev also needs -confirm-forever)")
	reason := flags.String("reason", "", "why (3-200 characters; audited, never logged)")
	apply := flags.Bool("apply", false, "write (default: dry run, nothing is written)")
	confirm := flags.String("confirm", "", "the database's environment (deployment_marker), typed exactly; required to write outside the local stack")
	confirmForever := flags.String("confirm-forever", "", "the user's id again; required for -forever outside local and dev")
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
	return in.validate(now)
}

// rawCommand is the parsed flags before validation.
type rawCommand struct {
	action                  action
	user, until, reason     string
	forever, apply          bool
	confirm, confirmForever string
}

func (in rawCommand) validate(now time.Time) (command, error) {
	if in.action == actionList {
		if in.user != "" || in.until != "" || in.forever || in.reason != "" || in.confirmForever != "" || in.apply {
			return command{}, errors.New("list takes no -user, -until, -forever, -reason, -confirm-forever or -apply")
		}
		return command{action: actionList, confirm: in.confirm}, nil
	}
	user, err := canonicalUser(in.user)
	if err != nil {
		return command{}, err
	}
	if err := checkReason(in.reason); err != nil {
		return command{}, err
	}
	cmd := command{action: in.action, user: user, reason: in.reason, apply: in.apply, confirm: in.confirm}
	if in.action == actionRevoke {
		if in.until != "" || in.forever || in.confirmForever != "" {
			return command{}, errors.New("revoke takes no -until, -forever or -confirm-forever")
		}
		return cmd, nil
	}
	cmd.until, err = in.grantEnd(now)
	cmd.confirmForever = in.confirmForever
	return cmd, err
}

// grantEnd is the grant's exclusive end: the day after -until at 00:00 UTC, or nil
// for -forever.
func (in rawCommand) grantEnd(now time.Time) (*time.Time, error) {
	if in.forever == (in.until != "") {
		return nil, errors.New("grant needs exactly one of -until or -forever")
	}
	if in.forever {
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

// dsnLoopback reports whether dsn (URL or keyword form) names this machine.
func dsnLoopback(dsn string) bool { return isLoopbackHost(dsnHost(dsn)) }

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
func isLoopbackHost(host string) bool {
	if host == "" || strings.HasPrefix(host, "/") || host == "localhost" {
		return true
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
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
