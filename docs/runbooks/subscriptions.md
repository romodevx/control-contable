# Runbook: subscriptions (`module_subscriptions`)

Decisions: [ADR-0019](../adr/0019-subscriptions-revenuecat.md). Threat model:
[threat-model-M7-subscriptions.md](../security/threat-model-M7-subscriptions.md). This page grows
with M7; M7-7.4 completes it (key rotation, RevenueCat outage, alias-conflict resolution,
re-enable, backlog).

## Comped entitlements (`cmd/comp`)

`comp` is complimentary `pro` for demos, QA, App Review and support goodwill (ADR-0019 D10).

```text
comp grant  -user <uuid> (-until YYYY-MM-DD | -forever) -reason <text> [-apply] [-confirm <env>] [-confirm-forever <uuid>]
comp revoke -user <uuid> -reason <text> [-apply] [-confirm <env>]
comp list
```

| | |
|---|---|
| Login | The operator's **own** database login in `COMP_DATABASE_URL`: a Cloud SQL IAM database user through the Cloud SQL Auth Proxy with IAM authentication in shared environments (grants: [deploy-gcp.md](deploy-gcp.md)); `cc_comp_operator` locally. Never a runtime or owner login: the command refuses a superuser, BYPASSRLS or owner login |
| Role | Every statement runs after `SET LOCAL ROLE cc_comp_admin`, whose policy admits only the named user's `comp` row |
| Operator | The audit row records PostgreSQL's `session_user`, never `$USER` or a flag |
| Environment | The **database's** `deployment_marker` row (migration `20261220001100`), read as `cc_comp_admin` after connecting; the operator's `APP_ENV` plays no part. Only `cc_owner` writes it and only `cc_comp_admin` reads it, so no session can override it. See "Environment marker" below |

Rules the command enforces:

- **Dry run by default.** `grant` and `revoke` print the effect and write nothing until `-apply`.
  A dry run still connects, to read the environment and check the confirmations.
- **Marker required.** A database without a `deployment_marker` row is refused, unless it is the
  compose stack (the `cc_comp_operator` login on a loopback host), which counts as `local`.
- **Typed confirmation.** Writing anywhere but `local`, or `dev` on the compose stack, needs
  `-confirm=<the database's environment>` typed exactly (`-confirm=production`; a shared dev
  database through the Auth Proxy needs `-confirm=dev`). A `-confirm` that does not match the
  database refuses everywhere, so a laptop still exporting `APP_ENV=dev` cannot reach
  production through the Auth Proxy without typing it.
- **Dates.** `-until 2027-01-31` grants through the end of that UTC day; it must be today or
  later and at most 365 days ahead.
- **Open-ended.** `-forever` outside `local` and `dev` also needs
  `-confirm-forever=<the same user id>`.
- **Reason.** 3–200 characters, required for grant and revoke. It reaches the audit row through
  `app.audit_reason` in the same transaction (the database refuses a comp change without one,
  and labels every comp change `comp_cli`) and is **never logged**. Account deletion redacts it.
- **Log line.** `comp_entitlement_changed` with `action` and `audit_id` only, in every
  environment: the audit row holds the user, operator, reason and time behind RLS. No user id,
  hash or pepper is involved (stdout echoes the id the operator typed, on their own terminal).

Rotating `PUSH_TOKEN_INDEX_PEPPER` (M7-7.4) changes every keyed user hash: inbox rows
pseudonymized at an account deletion keep the old-pepper hash, so they match logs written
before the rotation only.

`list` shows each user's latest comp from the audit trail, open-ended first, with a `STATUS`
column: `active`, or `expired` for a dated comp past its end (nothing deletes those rows). A comp granted before
the audit trail existed (before M7-1) has no audit row and is not listed: grant it again through
the command to bring it under audit.

### Environment marker

Each shared database must carry its environment before anyone runs `comp` there. Once per
environment, after the migrations (they create the table and read nothing environment-specific),
connected as `cc_owner` the way the migration job connects:

```sql
INSERT INTO deployment_marker (environment) VALUES ('<dev|staging|production>')
ON CONFLICT (singleton) DO UPDATE SET environment = excluded.environment, set_at = now();
```

The table holds one row (a CHECK on its key) of a known environment. The local compose stack
needs no row (it counts as `local`); `'local'` may be set there too.

Local example (the compose stack's operator login):

```bash
cd backend && COMP_DATABASE_URL='postgres://cc_comp_operator@localhost:5432/control_contable?sslmode=disable' \
  go run ./cmd/comp grant -user <uuid> -until 2027-01-31 -reason "App Review demo"
```

## Alerts

The backend writes one structured log line per signal (`jsonPayload.event`, never a user id,
a store id or a payload); `infra/gcp/modules/app/monitoring_subscriptions.tf` turns them into
log-based metrics and alert policies while `subscriptions_enabled = true`, on the API service
and the worker pool. The two age metrics are distributions with explicit bucket edges at 900 s
and 86400 s (up to 7 days), read with `ALIGN_PERCENTILE_99`: `ALIGN_MAX` is for numeric series
only. Start every investigation in Cloud Logging filtered to the event.

| Alert | Event (fields) | Fires when | First checks |
|---|---|---|---|
| Webhook authentication failures | `webhook_auth_failed` (`reason`) | > 20 in 5 min | A rotated bearer or signing secret not yet in RevenueCat, or someone probing the endpoint |
| RevenueCat read latency | `revenuecat_read` (`purpose`, `result`, `latency_ms`) | p95 > 1500 ms over 10 min | status.revenuecat.com; the circuit state |
| Reserved or total budget spent | `revenuecat_budget_spent` (`share`, `purpose`) | > 10 refusals of the reserved or total share in 10 min | A webhook storm or a backlog replay |
| Sync share exhausted | `revenuecat_budget_spent` (`share=sync`) | > 100 refusals in 10 min | App syncs answered 429 by our own budget (threat model T8): a sync flood, possibly many fresh trial accounts; check sign-ups and `subscription_sync` per user hash |
| Backlog older than 15 min | `subscriptions_reconcile_run` (`backlog_oldest_age_seconds`) | p99 > 900 s for 15 min | Worker running? RevenueCat reachable? `subscription_event_retry` lines say why |
| Sweep more than 24 h behind | `subscriptions_reconcile_run` (`sweep_lag_seconds`) | p99 > 86400 s | Worker schedule; the sweep share (`budget_spent` in the run line) |
| Worker not running | `subscriptions_reconcile_heartbeat` (`module_enabled`) | absent for 15 min | The worker pool is down or the job is stuck; while it is, no backlog, sweep or refund alert can fire |
| Repeated transfers | `subscription_transfer` (`subscription_hash`) | > 2 for one store subscription in 24 h | One purchase bouncing between accounts: shared Apple ID / Google account, or abuse |
| Alias conflict | `subscription_alias_conflict` | any | RevenueCat merged two of our users; both lost `pro` until resolved in RevenueCat (M7-7.4 procedure); comp as a temporary bridge |
| Holder conflict | `subscription_holder_conflict` | any | A subscription another user still holds; the next read of the holder settles it |
| Event gave up | `subscription_event_gave_up` | any | An event retried for 48 h; the sweep still reconciles the user |
| Null expiry | `subscription_null_expiry` | any | A lifetime or misconfigured product in the store; never granted |
| Sandbox outside the allowlist | `subscription_sandbox_not_allowlisted` | any | A sandbox purchase reached production for a user off `sandbox_allowed_users`; never granted |
| Sandbox active in production | `subscription_sandbox_active` | any | An allowlisted reviewer holds `pro` from a sandbox purchase (capped at 24 h); expected during App Review only |
| RevenueCat circuit open | `revenuecat_circuit_state` (`state=open`) | any | Five consecutive failed reads; reads resume after the cooldown (`state=closed`) |
| Sweep revoked pro | `subscriptions_sweep_mismatch` (`reason=pro_revoked`) | any | A revocation the webhook path missed: check webhook delivery in RevenueCat |

Other lines without an alert: `subscription_event_outcome` (`type`, `outcome`: events by type
and outcome), `subscription_sync` (app syncs, `replay`, `outcome`), `comp_entitlement_changed`
(the comp CLI, on the operator's terminal).
