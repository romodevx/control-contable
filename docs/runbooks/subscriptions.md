# Runbook: subscriptions (`module_subscriptions`)

Decisions: [ADR-0019](../adr/0019-subscriptions-revenuecat.md). Threat model:
[threat-model-M7-subscriptions.md](../security/threat-model-M7-subscriptions.md). Module page:
[docs/modules/subscriptions.md](../modules/subscriptions.md).

| Need | Section |
|---|---|
| Give or take away complimentary `pro` | [Comped entitlements](#comped-entitlements-cmdcomp), [with an IAM login](#comp-in-a-shared-environment-iam-login-and-typed-confirmation) |
| Rotate a secret | [Secret rotation](#secret-rotation) |
| RevenueCat is down or slow | [RevenueCat outage](#revenuecat-outage) |
| Two of our users share one RevenueCat customer | [Alias conflict](#alias-conflict-conflict_multi_user) |
| The module was OFF and is coming back | [Re-enable](#re-enable-module_subscriptions) |
| Inbox backlog or sweep lag alert | [Backlog and sweep lag](#backlog-and-sweep-lag) |
| What the module can carry | [Capacity](#capacity-and-load-test-results) |
| An alert fired | [Alerts](#alerts) |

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

### Comp in a shared environment: IAM login and typed confirmation

Shared databases (staging, production) are reached only with **your own** Cloud SQL IAM database
user through the Cloud SQL Auth Proxy, never a runtime or owner login. Prerequisites, once per
operator: the login exists as an IAM database user, has `CONNECT` on the application database and
`cc_comp_admin` with `SET` only ([deploy-gcp.md, roles](deploy-gcp.md)); the database's
`deployment_marker` row exists (above).

```bash
# 1. Start the proxy with IAM database authentication, on a port of your choice.
cloud-sql-proxy --auto-iam-authn --port 5433 <project>:<region>:<instance>
# 2. Dry run first: it connects, reads the marker, checks the confirmations, writes nothing.
cd backend && COMP_DATABASE_URL='postgres://<iam-user>@127.0.0.1:5433/control_contable?sslmode=disable' \
  go run ./cmd/comp grant -user <uuid> -until 2027-01-31 -reason "App Review demo" -confirm=staging
# 3. The same command with -apply writes one comp row and one audit row naming you.
```

- `-confirm=` must be the **database's** environment (`staging`, `production`), typed by the
  operator. A wrong or missing value refuses; there is no way to turn the check off.
- `-forever` outside `local` and `dev` also needs `-confirm-forever=<the same user id>`.
- Verify: `go run ./cmd/comp list` shows the grant; the audit row's operator is your IAM user.
- Comp is also the audited bridge while a user waits on an alias conflict or an outage below.

## Secret rotation

Schedule: every 180 days and on any suspected leak (ADR-0019 D5). Everything is a Secret Manager
version plus a new Cloud Run revision; **no code change, no downtime**. Rehearse on staging first.

| Secret | Steps | Failure window |
|---|---|---|
| Webhook bearer (`REVENUECAT_WEBHOOK_AUTH`) | 1. Copy the current value into `REVENUECAT_WEBHOOK_AUTH_PREVIOUS`, add the new value as the secret's latest version and deploy the API revision (both are accepted): the exact commands are under [Bearer rotation commands](#bearer-rotation-commands). 2. In RevenueCat, change the integration's Authorization header to the new value. 3. After 24 h with `webhook_auth_failed` quiet, remove `…_PREVIOUS` (same section) | None |
| Signing secret (`REVENUECAT_WEBHOOK_SIGNING_SECRET`) | RevenueCat invalidates the old secret when you rotate it, so there is a short window. 1. Rotate in RevenueCat and copy the new value. 2. Add it as a Secret Manager version. 3. Deploy the API revision (minutes) | Deliveries in the window answer `401` and are retried by RevenueCat for about 80 minutes; the worker, the daily sweep and the app's sync cover anything later. `webhook_auth_failed` fires: expected, note it in the change |
| RevenueCat v2 API key (`REVENUECAT_API_KEY`) | 1. Create the new key in RevenueCat with `customer_information:customers:read` and `customer_information:subscriptions:read` only. 2. Add the Secret Manager version. 3. Deploy the **API and the worker**. 4. Revoke the old key in RevenueCat | None while both keys are valid |
| `SUBSCRIPTIONS_DATABASE_URL` (`cc_webhook` password) | Follow [key-rotation.md](key-rotation.md) for role passwords: set the new verifier, add the version, deploy API and worker | A pool reconnect |
| `PUSH_TOKEN_INDEX_PEPPER` | Changes every keyed user hash (logs, the sandbox allowlist). Recompute `REVENUECAT_SANDBOX_ALLOWED_USERS` in the same change ([key-rotation.md](key-rotation.md)) | Log correlation across the rotation; App Review's sandbox access fails closed until the allowlist matches |

### Bearer rotation commands

`REVENUECAT_WEBHOOK_AUTH_PREVIOUS` is not declared in Terraform (`secrets.tf`: retired values
exist only while a rotation is in flight), so the rotation creates, injects and removes it by
hand. Placeholders: `<project>`, `<region>`, `<prefix>` (the env's `name_prefix`) and `<api-sa>`
(`terraform output service_accounts`, key `api`). No value ever appears on a command line: each
one comes from Secret Manager or standard input. Do not run `terraform apply` between steps 1
and 3: it would drop the hand-injected variable (the API service's env is Terraform-managed).

```sh
# 1a. Once per rotation: the slot for the outgoing value, readable by the API only.
gcloud secrets create <prefix>-revenuecat-webhook-auth-previous --project=<project> \
  --replication-policy=user-managed --locations=<region>
gcloud secrets add-iam-policy-binding <prefix>-revenuecat-webhook-auth-previous --project=<project> \
  --member=serviceAccount:<api-sa> --role=roles/secretmanager.secretAccessor
# 1b. The outgoing value into the slot, straight from Secret Manager.
gcloud secrets versions access latest --secret=<prefix>-revenuecat-webhook-auth --project=<project> \
  | gcloud secrets versions add <prefix>-revenuecat-webhook-auth-previous --project=<project> --data-file=-
# 1c. The new value (paste it, then Ctrl-D).
gcloud secrets versions add <prefix>-revenuecat-webhook-auth --project=<project> --data-file=-
# 1d. A new API revision that reads both.
gcloud run services update <prefix>-api --project=<project> --region=<region> \
  --update-secrets=REVENUECAT_WEBHOOK_AUTH_PREVIOUS=<prefix>-revenuecat-webhook-auth-previous:latest
# 3. After 24 h with webhook_auth_failed quiet: stop accepting the old value, then delete it.
gcloud run services update <prefix>-api --project=<project> --region=<region> \
  --remove-secrets=REVENUECAT_WEBHOOK_AUTH_PREVIOUS
gcloud secrets delete <prefix>-revenuecat-webhook-auth-previous --project=<project>
```

After any rotation: `webhook_auth_failed` back to zero within 5 minutes, one `revenuecat_read`
line with `result=ok` from both the API and the worker, and a staging purchase reaching `pro`.
Never put a value in a ticket, a chat or a command line: paste into the console or use
`gcloud secrets versions add … --data-file=-` from standard input.

## RevenueCat outage

What the system does by itself (ADR-0019 D8): reads and writes keep working (the access policy
never calls RevenueCat); a held `pro` stays until its own `ends_at`; the webhook answers `200` and
stores the event; `syncSubscription` answers `503 upstream_unavailable` and the app keeps its last
status; five consecutive transport errors, timeouts or `5xx` open the breaker for 30 seconds
(`revenuecat_circuit_state state=open`). A `429` or `404` never opens it.

1. Confirm: status.revenuecat.com and the `revenuecat_read` lines (`result`, `latency_ms`).
2. **Do nothing to the data.** Do not toggle the flag: events would then be refused with `404`.
3. Watch `backlog_oldest_age_seconds` in the `subscriptions_reconcile_run` line: it grows during
   the outage and drains by itself afterwards (retries back off from 1 minute to 1 hour and give
   up at 48 hours; the daily sweep covers any event that gives up).
4. A renewal that lands during the outage shows read-only until RevenueCat is back. If a paying
   user writes in, grant a dated comp (above) and say so in the reason.
5. After recovery: breaker `closed`, backlog age falling, no `subscription_event_gave_up`. A
   refund missed in the window is caught by the sweep within 24 hours.

## Alias conflict (`conflict_multi_user`)

**Symptom.** `subscription_alias_conflict` (any occurrence). RevenueCat merged two of our users
into one customer (a shared device, a patched client calling `logIn` with another id, or a
transfer to two users). **Neither user has `pro`** until it is resolved; both keep their data and
read access. It is also a security event: treat the first one as possible abuse, not only support.

1. Identify the customer. The inbox row of the triggering event (`revenuecat_events`, as the
   database owner, never in a ticket) names the ids; a conflict found by a sync, sweep or
   reconcile pull is logged with keyed hashes only, so use the log time to find the matching
   event or ask the user who wrote in. Log retention must be at least 90 days for this.
2. Decide who legitimately owns the purchase: the store account and the purchase date against the
   account that bought it (support asks the users; never decide from the logs alone).
3. In RevenueCat, open the customer (search by either user UUID) and leave the subscription on
   the rightful owner's App User ID only. If the dashboard cannot separate the merged ids, ask
   RevenueCat support to do it. Who can do what in RevenueCat's customer tools is not
   verified here: it is part of the live check owed with O1 and the device matrix (M7-7.3).
4. Bridge meanwhile: grant the rightful owner a dated comp ([above](#comp-in-a-shared-environment-iam-login-and-typed-confirmation)),
   reason "alias conflict, ticket <n>".
5. Verify: the owner's next sync (the user opens Planes or relaunches the app) or the next
   reconcile pull shows `pro` for the owner and none for the other; no new
   `subscription_alias_conflict`. Revoke the bridge comp when `pro` is back.

## Re-enable `module_subscriptions`

While the flag is OFF the three operations answer `404`: RevenueCat's deliveries are refused and
eventually dropped, so state can drift (an expired or refunded user still holding `pro`, a
renewal not applied). Held `pro` rows keep working meanwhile, and comp grants never needed the module.

1. Turn the flag ON (staging first; shared environments need the owner's approval).
2. The worker's **re-enable pass** re-reads every non-`none` subscription row not fully read since
   the flag came back ON, in the next 5-minute runs; the daily sweep then covers every `pro` holder (active or in billing grace).
3. Check the `subscriptions_reconcile_run` line: `reads.reenable` rises to the row count, then
   0; `sweep_mismatch` shows what the OFF window had missed (`pro_revoked`, `pro_granted`,
   `expiry_changed`); `budget_spent` empty. A large number of changes after a long OFF window
   is expected.
4. Spot check one refunded and one renewed user through `GET /v1/subscription`.

## Backlog and sweep lag

Both come from the `subscriptions_reconcile_run` line (one per run, every 5 minutes) and the
`subscriptions_reconcile_heartbeat` line (one per run even when the module is OFF).

| Signal | Healthy | If not |
|---|---|---|
| `backlog_oldest_age_seconds` | below 900 | 1. Heartbeat present? If absent the worker is down or stuck: restart the worker pool. 2. A burst of events: each run retries due events oldest first, one pull per user however many of their events are due, until the backlog's time share (96 s) or the reserved budget share runs out; the ceiling is about 72 distinct users per run (about 860 an hour), see [Capacity](#capacity-and-load-test-results). `budget_spent` containing `backlog` is the normal end of a run that did not drain the backlog. Nothing is lost, and sync, the near-expiry pass and the daily sweep converge users sooner; see [Capacity](#capacity-and-load-test-results). 3. `subscription_event_retry` lines give the cause per event (`budget_spent`, `upstream`). 4. `subscription_event_gave_up`: an event retried for 48 h; the sweep still reconciles that user |
| `sweep_lag_seconds` | below 86400 | The oldest `pro` holder (active or in billing grace) was last fully read more than a day ago. Worker down, the sweep share spent (`budget_spent` has `sweep`), or `read_failed.sweep` rising (one customer's read keeps failing: it moves to the back of the list and raises `subscriptions_reconcile_read_failed` with `consecutive_failures`) |
| `sweep_mismatch.pro_revoked` | 0 | Each one is a lost revocation: RevenueCat delivery is missing events. Check the integration's delivery log in RevenueCat and `webhook_auth_failed` |
| `read_failed` | empty | Per-phase counts of failed reads |

The pending inbox can be inspected as the database owner:
`SELECT outcome, count(*), min(received_at) FROM revenuecat_events WHERE processed_at IS NULL GROUP BY 1`.
Never delete rows by hand; they leave by the worker or the 90-day purge.

## Capacity and load test results

From the local k6 runs of M7-7.2 against the dev fake (`loadtest/k6/README.md`; local numbers,
not production capacity). The finding that matters for operations: **a RevenueCat snapshot costs
three requests** (customer, aliases, subscriptions), so the shares of the shared bucket cover
fewer reads than their request figures suggest.

| Share | Requests per minute | Reads per minute (3 requests each) |
|---|---|---|
| Webhook and backlog (reserved) | 216 | 72 |
| App sync | 96 | 32 |
| Daily sweep | 120 | 40 |
| Whole bucket (self-cap) | 432 | 144 |

Consequences: a webhook burst above about one event per second for distinct users is **stored
and retried** (still `200` to RevenueCat), not lost; sync above about 32 per minute across all
users is answered `429` with `Retry-After`, and the app retries. The backlog is bounded by the budget, not by a batch (PLAN §8.1): each 5-minute run pages
through due events until its time share (40 % of the 4-minute run, 96 s) passes or the reserved
share refuses a read, then yields. The reserved bucket holds 216 requests and refills in a minute,
so it is full when a run starts (unless webhooks are spending it) and the backlog stops at the
first refusal: **about 72 distinct users per run (216 / 3), plus the trickle refilled while it
drains (1.2 pulls a second), roughly 860 users an hour or 20 k a day**. Events are not the unit:
one pull settles every pending event of its user, so the k6 burst of 15,001 events from 30 users
drains in one run. A burst spread over N distinct users needs about N / 72 runs (15 k distinct
users: about 17 hours, with the 15-minute backlog alert firing meanwhile; users still converge
sooner through sync and the near-expiry pass). Raising that ceiling means a larger reserved share
or waiting for tokens inside the 96 s (an ADR-0019 D8 change). The sweep covers `40 x 1440 =
57,600` active `pro` users a day. Revisit these shares with RevenueCat's own limits before launch.

## Alerts

The backend writes one structured log line per signal (`jsonPayload.event`, never a user id,
a store id or a payload); `infra/gcp/modules/app/monitoring_subscriptions.tf` turns them into
log-based metrics and alert policies while `subscriptions_enabled = true`, on the API service
and the worker pool. The two age metrics are distributions with explicit bucket edges at 900 s
and 86400 s (up to 7 days), read with `ALIGN_PERCENTILE_99`: `ALIGN_MAX` is for numeric series
only. Start every investigation in Cloud Logging filtered to the event.

| Alert | Event (fields) | Fires when | First checks |
|---|---|---|---|
| Webhook authentication failures | `webhook_auth_failed` (`reason`, `suppressed`) | > 20 in 5 min | A rotated bearer or signing secret not yet in RevenueCat, or someone probing the endpoint. Each API instance samples each `reason` (`bearer`, `body`, `signature_malformed`, `signature_stale`, `signature_mismatch`) on its own: the first 25 failures of a 5-minute window line by line, then one line per 10 s whose `suppressed` counts the failures of that reason not logged since its previous line. A bad-bearer flood therefore cannot hide signature failures from a botched secret rotation. The alert sees every failure up to its threshold. Dashboards for flood volume use the Cloud Run `401` request count for the webhook route (`run.googleapis.com/request_count`, `response_code=401`), not the sampled line count (PR-2) |
| RevenueCat read latency | `revenuecat_read` (`purpose`, `result`, `latency_ms`) | p95 > 1500 ms over 10 min | status.revenuecat.com; the circuit state |
| Reserved or total budget spent | `revenuecat_budget_spent` (`share`, `purpose`) | > 10 refusals of the reserved or total share in 10 min | A webhook storm or a backlog replay |
| Sync share exhausted | `revenuecat_budget_spent` (`share=sync`) | > 100 refusals in 10 min | App syncs answered 429 by our own budget (threat model T8): a sync flood, possibly many fresh trial accounts; check sign-ups and `subscription_sync` per user hash |
| Backlog older than 15 min | `subscriptions_reconcile_run` (`backlog_oldest_age_seconds`) | p99 > 900 s for 15 min | Worker running? RevenueCat reachable? `subscription_event_retry` lines say why |
| Sweep more than 24 h behind | `subscriptions_reconcile_run` (`sweep_lag_seconds`) | p99 > 86400 s | Worker schedule; the sweep share (`budget_spent` in the run line) |
| Worker not running | `subscriptions_reconcile_heartbeat` (`module_enabled`) | absent for 15 min | The worker pool is down or the job is stuck; while it is, no backlog, sweep or refund alert can fire |
| Transfers above baseline | `subscription_transfer` (no metric label; `subscription_hash` in the log line only) | > 2 in 24 h, all subscriptions | One purchase bouncing between accounts: shared Apple ID / Google account, or abuse. Group the day's `subscription_transfer` lines by `jsonPayload.subscription_hash` to find it; the keyed hash is never a metric label (cardinality, security review M7 L3) |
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
