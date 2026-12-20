//go:build integration

package migrations_test

import (
	"context"
	"database/sql"
	"fmt"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
)

// FOLLOW-UPS row 134 (FU2 security gate, LOW latent). The devices_claim_* policies are
// TO cc_auth_definer and widen on app.device_claim_id / app.device_claim_hmac, settings
// any session can set before calling a cc_auth_definer function. claim_push_token
// overwrites both before it reads and filters its DELETE on its own arguments, and it is
// the only function running as a claim-policy role that references devices. These tests
// pin both facts; a dedicated definer role (the FU2-2 pattern) is the follow-up that
// removes the shared role altogether.

const claimPushTokenFn = "claim_push_token(uuid,uuid,text,bytea,smallint,bytea,text)"

// presetClaimSQL binds A's installation id and token HMAC the way the policies read them.
// is_local false is a session-level setting: the transaction's end reverts neither it nor
// the function's transaction-local clear, so it is undone explicitly.
const presetClaimSQL = `
SELECT set_config('app.device_claim_id', $1, $3),
       set_config('app.device_claim_hmac', encode(sha256(convert_to($2::text || '/hmac', 'UTF8')), 'hex'), $3)`

// B pre-sets the claim settings to A's installation and token, then registers its own
// device: A keeps its row, B sees only its own, and the scope is cleared inside the call.
func TestClaimPushToken_PresetClaimSettingsReachNoOtherUser(t *testing.T) {
	for _, tc := range []struct {
		name    string
		session bool
	}{
		{name: "transaction-local preset"},
		{name: "session-level preset", session: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			db := pgtest.NewDatabase(t)
			app := db.Connect(t, pgtest.RoleApp)
			seedUsers(t, app, userA, userB)
			phoneA, phoneB := installation(userA, 1), installation(userB, 1)
			require.True(t, claim(t, app, userA, phoneA, "token-a"))

			conn, err := app.Conn(t.Context())
			require.NoError(t, err)
			t.Cleanup(func() { _ = conn.Close() })
			var boundID, boundHMAC string
			require.NoError(t, asUserOn(t.Context(), conn, userB, func(tx *sql.Tx) error {
				if _, err := tx.ExecContext(t.Context(), presetClaimSQL, phoneA, "token-a", !tc.session); err != nil {
					return err
				}
				var created bool
				if err := tx.QueryRowContext(t.Context(), claimSQL, userB, phoneB, "token-b").Scan(&created); err != nil {
					return err
				}
				return tx.QueryRowContext(t.Context(), `
SELECT coalesce(current_setting('app.device_claim_id', true), ''),
       coalesce(current_setting('app.device_claim_hmac', true), '')`).Scan(&boundID, &boundHMAC)
			}))
			for _, setting := range []string{"app.device_claim_id", "app.device_claim_hmac"} {
				_, err = conn.ExecContext(t.Context(), "RESET "+setting)
				require.NoError(t, err)
			}

			assert.Empty(t, boundID, "the claim overwrote the preset installation id")
			assert.Empty(t, boundHMAC, "the claim overwrote the preset token HMAC")
			assert.Equal(t, []string{phoneA}, devicesOf(t, app, userA), "A's device survives B's widened claim")
			assert.Equal(t, []string{phoneB}, devicesOf(t, app, userB))
			require.NoError(t, pgtest.CheckCannotSee(t.Context(), app, devicesTable, userB, userA))
		})
	}
}

// Catalog guard: no function other than claim_push_token that runs with the privileges
// of a role named by a devices_claim_* policy may reference devices: such a function
// would see and delete any user's device once a caller pre-sets the claim settings.
//   - "runs as": owned by the role or by any role inheriting its privileges (RLS applies a
//     policy to every role that has the privileges of its target), superusers aside
//     (they bypass RLS); every schema, trigger functions included.
//   - "references": the word devices anywhere in the definition, or a pg_depend edge to
//     the table (SQL-standard bodies record one).
//   - invoker functions count too: a definer that calls one, or a trigger it fires (no
//     EXECUTE check at fire time), runs it with the definer's privileges.
//   - dynamic SQL (plpgsql EXECUTE) in a definer function owned that way cannot be
//     checked statically, so it is refused outright (security review PR-2 F2).
func TestDevicesClaimPolicies_OnlyClaimPushTokenRunsUnderThem(t *testing.T) {
	owner := pgtest.NewDatabase(t).Connect(t, pgtest.RoleOwner)
	assertClaimScopeGuard(t, owner, nil)
}

// claimPolicyRolesSQL lists the roles the devices_claim_* policies apply to.
const claimPolicyRolesSQL = `
SELECT DISTINCT r.rolname FROM pg_policy p
JOIN pg_class c ON c.oid = p.polrelid
CROSS JOIN LATERAL unnest(p.polroles) AS pr(oid)
JOIN pg_roles r ON r.oid = pr.oid
WHERE c.oid = 'public.devices'::regclass AND p.polname LIKE 'devices\_claim\_%'
ORDER BY 1`

// claimScopeFunctionsSQL lists the functions matching %s (a predicate on p, o = owner,
// r = policy role) among non-superuser-owned functions in every schema.
const claimScopeFunctionsSQL = `
SELECT DISTINCT p.oid::regprocedure::text FROM pg_proc p
JOIN pg_roles o ON o.oid = p.proowner AND NOT o.rolsuper
JOIN pg_roles r ON r.rolname = ANY ($1::text[])
WHERE p.prokind IN ('f', 'p') AND (%s)
ORDER BY 1`

const (
	runsAsClaimRole  = "pg_has_role(o.oid, r.oid, 'USAGE')"
	referencesDevice = "(pg_get_functiondef(p.oid) ~* '\\mdevices\\M' OR EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_proc'::regclass AND d.objid = p.oid AND d.refclassid = 'pg_class'::regclass AND d.refobjid = 'public.devices'::regclass))"
	reachableInvoker = "NOT p.prosecdef AND (has_function_privilege(r.oid, p.oid, 'EXECUTE') OR p.prorettype = 'trigger'::regtype)"
	dynamicSQL       = "p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql') AND p.prosrc ~* '\\mEXECUTE\\M'"
)

// assertClaimScopeGuard runs the guard's assertions; mutate (nil in the real test) lets
// the mutation checks plant a violation first.
func assertClaimScopeGuard(t *testing.T, owner *sql.DB, mutate func()) {
	t.Helper()
	roles := queryStrings(t, owner, claimPolicyRolesSQL)
	require.Equal(t, []string{authDefinerRole}, roles, "the claim policies name one role; extend this guard if that changes")
	if mutate != nil {
		mutate()
	}
	functions := func(predicate string) []string {
		return queryStrings(t, owner, fmt.Sprintf(claimScopeFunctionsSQL, predicate), "{"+strings.Join(roles, ",")+"}")
	}
	assert.Equal(t, []string{claimPushTokenFn}, functions(runsAsClaimRole+" AND p.prosecdef AND "+referencesDevice),
		"only claim_push_token may be a claim-role definer function that references devices")
	assert.Empty(t, functions(reachableInvoker+" AND "+referencesDevice),
		"an invoker or trigger function a claim-role definer can run must not reference devices")
	assert.Empty(t, functions(runsAsClaimRole+" AND p.prosecdef AND "+dynamicSQL),
		"a claim-role definer function must not run dynamic SQL: its reach cannot be checked")
}

// asUserOn is pgtest.AsUser on one pinned session, so a session-level setting can be
// reset on the same connection afterwards.
func asUserOn(ctx context.Context, conn *sql.Conn, userID string, fn func(*sql.Tx) error) error {
	tx, err := conn.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, "SELECT set_config('app.current_user_id', $1, true)", userID); err != nil {
		_ = tx.Rollback()
		return err
	}
	if err := fn(tx); err != nil {
		_ = tx.Rollback()
		return err
	}
	return tx.Commit()
}
