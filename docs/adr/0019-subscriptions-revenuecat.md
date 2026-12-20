# ADR-0019 — Subscriptions through RevenueCat: source of truth, ingestion and failure modes

| Field | Value |
|---|---|
| Status | **Proposed** (2026-12-19, M7-0.1), **amended** the same day after the security review of PR #325 (R1–R5 and S1–S7 applied: D2, D3, D4, D5, D7, D8, D9, D10, D12). Accepted when the owner approves [PLAN-subscriptions.md](../project-specs/PLAN-subscriptions.md). **Amended again** after the M7-2 code and security reviews (PR #330): D2 (grace from the active-entitlement deadline, entitlement `lookup_key`, aliases on every pull), D3 (transfer conflicts), D7 (production sandbox requires the allowlist), D8 (role grants, share semantics). **Amended** at the M7 epic gate (PR #340): D2 (the sweep covers grace-period holders) and D4 (shipped schema: candidates and attempt columns, the keyed-hash purge, `deployment_marker`, the dropped objects) |
| Date | 2026-12-19 |
| Related | [PLAN-subscriptions.md](../project-specs/PLAN-subscriptions.md), [threat model](../security/threat-model-M7-subscriptions.md), [ADR-0001](0001-stack.md) (RevenueCat, `purchases_flutter` pin, `cc_webhook`), [ADR-0005](0005-rate-limits-in-postgres.md), [ADR-0011](0011-access-and-authorization.md) (access policy, per-scheme authentication), [ADR-0016](0016-ai-metering-and-quotas.md) (paid AI quotas read the access level), [data-model.md](../architecture/data-model.md), [c4.md](../architecture/c4.md) (webhook sequence), PRD §6 US-S1/US-S2 and §7 |
| Owner | architect |

## Context

M7 sells one entitlement, `pro`, through App Store and Google Play auto-renewing
subscriptions (weekly, monthly, yearly; prices are set in the stores, OB1). RevenueCat (RC)
validates receipts and tracks store state. The backend must turn that state into the
`entitlements` row that `access.Policy` already reads inside every write transaction
(ADR-0011 §1, §3).

What exists today:

- `entitlements` (P0-11) with kinds `trial` (cc_app), `pro` (cc_webhook, RLS-limited to
  `kind = 'pro'` and the context user) and `comp` (cc_owner). `pro` requires
  `rc_product_id`, `rc_original_transaction_id` and a non-null `ends_at`.
- `access.Summary.View` and `accesshttp.Summary` are the only computation and presenter of
  `AccessSummary` (frozen). `getMe` and `getDashboard` already serve it with the flag OFF.
- Draft (never frozen) operations `getSubscription`, `syncSubscription` and
  `receiveRevenueCatWebhook`, and the `revenueCatWebhookSecret` security scheme. The router
  authenticates each operation with its own scheme only and refuses to boot without an
  authenticator for a built operation (ADR-0011 §2).
- `module_subscriptions` is registered (baseline migration) and in the `demo_monetization`
  preset.

RC facts this ADR relies on (RC docs, checked 2026-12-19; re-checked in Context7/RC docs by
M7-2.2 before the client is written):

- Webhooks carry an `Authorization` header value configured in the dashboard, and can also be
  HMAC-signed: `X-RevenueCat-Webhook-Signature: t=<unix>,v1=<hex HMAC-SHA256 of "<t>.<raw body>">`.
  Rotating the signing secret invalidates the old one immediately.
- Delivery: non-2xx or no answer within 60 s → up to 5 retries (≈ 2.5, 5, 10, 20, 40 min,
  jittered). Retries reuse `event.id` and `event_timestamp_ms`. Duplicates happen. Most events
  arrive in 5–60 s; cancellations can take up to ≈ 2 h. RC's own advice is to answer fast and
  re-fetch the customer rather than derive state per event type.
- Refund = `CANCELLATION` with `cancel_reason = CUSTOMER_SUPPORT` (auto-renew may still read
  on); reversal = `REFUND_REVERSED`. Billing: `BILLING_ISSUE` (with
  `grace_period_expiration_at_ms`), then `EXPIRATION` with `BILLING_ERROR` if not recovered.
  `TRANSFER` carries `transferred_from` / `transferred_to`.
- REST API v2 (`https://api.revenuecat.com/v2`, `Authorization: Bearer <v2 secret key>`):
  `GET /projects/{project_id}/customers/{customer_id}` (permission
  `customer_information:customers:read`) returns `active_entitlements` (`entitlement_id`,
  `expires_at` ms or null), with the subscriptions under
  `/projects/{project_id}/customers/{customer_id}/subscriptions` (`status` ∈ `trialing`,
  `active`, `expired`, `in_grace_period`, `in_billing_retry`, `paused`, `unknown`,
  `incomplete`; `gives_access`; `auto_renewal_status`; `current_period_ends_at`; `store`;
  `environment`; `product_id`; `management_url`). Customer-information domain limit:
  480 requests/min, `429` + `Retry-After` beyond it.

## Options considered

### 1. Source of truth

| Option | For | Against |
|---|---|---|
| **A. RC is the source of truth; our `subscriptions` + `entitlements.pro` are a derived, locally authoritative cache** | The access check stays a local read in the caller's transaction (no network on the write path, ADR-0011). RLS and the per-kind write policies keep working. RC down ≠ app down | Cache can lag RC by the webhook delay; needs reconciliation |
| B. Ask RC on every access decision | Always fresh | Network call inside every record create; RC outage = nobody can write; 480 rpm limit; breaks `ReserveRecord`'s single-transaction design |
| C. Our table is the truth; RC only feeds events we interpret | No dependency on RC reads | We would re-implement store state machines per event type, the thing RC exists to do; out-of-order events corrupt state |

### 2. How state reaches us

| Option | For | Against |
|---|---|---|
| A. Derive state from each webhook payload | One network hop | Per-type state machine, ordering bugs, trusts the payload |
| **B. Webhook as a signal, then pull the customer from REST v2 ("poke and pull"), plus a post-purchase sync and a targeted reconcile job** | The payload is never trusted for state, so a forged or replayed body can only cause a re-read. Ordering collapses to "latest read wins". RC's recommended pattern | One REST call per event (well under 480 rpm at our scale) |
| C. Polling only | No public endpoint | Minutes of lag after purchase; cost grows with users; still needs a sync for UX |

### 3. Comped access for demos and QA

| Option | For | Against |
|---|---|---|
| **A. Existing `comp` entitlement, granted by an operator as `cc_owner`** | Already modelled, RLS-scoped, no store or RC involved, works with `module_subscriptions` OFF | Needs an operator CLI and an audit trail |
| B. RC promotional entitlements | Visible in RC | Needs the RC account (owner-blocked), turns demos into `pro`, mixes paid and free in revenue data |

## Decision

### D1. RevenueCat is the source of truth; we keep a derived cache (option 1A)

- `subscriptions` holds one row per user that RC knows about: the mirror of the RC customer
  (state, plan, expiry, renewal flag, environment, `rc_state_at`). `entitlements(kind='pro')`
  is the only thing `access.Policy` reads. Neither is ever edited by hand or by a user call;
  both are rewritten only from an RC read.
- `access.Policy`, `access.Summary.View` and `accesshttp.Summary` are unchanged. `pro` beats
  `comp` beats `trial` (existing `paidPrecedence`). The trial rules apply whatever the flag
  says. `getSubscription` uses the same presenter (ADR-0011 §3).
- Turning `module_subscriptions` OFF hides the three operations (404, webhook included) but
  does **not** revoke `pro` rows: users who paid keep access until `ends_at`. On re-enable,
  the reconcile job (D3) re-reads every user whose row is still active or recently expired.

### D2. Poke and pull (option 2B)

- **Webhook** `POST /v1/webhooks/revenuecat`: authenticate (D5) → bound the body (64 KiB) →
  validate the subset we rely on → `INSERT … ON CONFLICT (event_id) DO NOTHING` into the
  `revenuecat_events` inbox with an **allowlisted projection** of the payload and the SHA-256
  of the verified raw bytes (D4) → process inline (D3) within a 10 s budget → `200`. A
  duplicate `event.id` is a `200` no-op.
- **Post-purchase sync** `POST /v1/subscription/sync`: the app calls it after a purchase or a
  restore. It pulls RC for the **authenticated principal only** (the user id comes from the
  token, never from the body) through the same upsert path, then answers the refreshed
  `SubscriptionStatus`.
- **Reconcile job** (worker, leader-elected, every 5 min): (a) retries unprocessed inbox
  events with exponential backoff and jitter (1 min → 1 h, give up and alert after 48 h);
  (b) re-reads users whose `pro.ends_at` falls in the next 6 h or passed in the last 24 h
  while `will_renew` was true (a renewal webhook may be late); (c) after a flag re-enable,
  re-reads every non-`none` row once; (d) **daily sweep**: every user holding `pro` whose row is
  `active` or `grace_period` is re-read at least once every 24 h (grace holders since the M7
  epic security review L1, migration 1200: their stored deadline can be 30 days out, beyond
  list (b)), so a refund or chargeback whose deliveries were all
  lost (flag OFF window, a long DB outage, a botched rotation) is caught within a day on any
  plan length, not at the end of a yearly period. The sweep is spread evenly over the day
  (`ceil(holders / 288)` users per 5-minute run, **stalest `last_full_read_at` first**, chosen
  by the database each run, so a restarted worker loses nothing; *amended at M7-3 review,
  which replaced an in-memory `user_id` cursor*). The lists order by `last_attempt_at`: a
  failed reconcile read stamps it and counts `read_failures` (reset by the next stored read),
  so a customer whose read keeps failing moves to the back, is retried every pass, and
  raises the `subscriptions_reconcile_read_failed` event with `consecutive_failures`
  instead of stalling the sweep (security review M7-3 N1). Lists
  (b) and (c) are database-derived too: (b) skips users read within the hour, stalest
  first, and (c) re-reads rows not fully read since `module_subscriptions` was last turned
  ON (`feature_flags.updated_at`). Each phase gets its own share of the run's time, so a
  slow RC cannot let the backlog starve (b)–(d). The sweep runs at the lowest
  priority, and may spend at most **25 % of RC's 480 rpm budget (120 rpm)** through the shared
  RC token bucket (D8); when its share is spent it yields and resumes next run. Each sweep read
  that changes the stored decision increments `subscriptions_sweep_mismatch_total{reason}`
  (alert on any `pro_revoked` mismatch: it means a lost revocation). Metrics are structured
  logs, as in the rest of the repo: one `subscriptions_reconcile_run` summary per run (counts
  per phase, mismatches by reason, `sweep_lag_seconds`) and an `event`-tagged line per
  alertable case for the log-match alert policies (M7-4.5). Polling is limited to
  these four bounded cases.
- **State mapping** (domain, pure, table-tested):
  - `pro.ends_at` = `active_entitlements[pro].expires_at` (RC already extends it through the
    store's billing grace). Concretely (M7-2 review): the subscription's `ends_at` is the end of
    the latest billing period and is **not** extended during grace; while `status =
    in_grace_period` and `gives_access = true`, the access end is the customer's
    `active_entitlements[].expires_at` for the subscription's entitlement (RC: "a period's grace
    deadline counts as that period's end"), bounded at 30 days past `ends_at`. No active
    entitlement → no grace access (fail closed; the Google Play pre-extension lapse). The
    entitlement is matched by its **`lookup_key`** (`REVENUECAT_ENTITLEMENT_ID=pro`), never by
    RC's opaque `entl…` id. Sources: MODULE-subscriptions §3.4. Several store subscriptions (iOS + Android): the latest expiry wins.
    A subscription that maps to `pro` with `gives_access = true` and a future period end also
    counts (RC's active-entitlement list has been reported empty for moments around a
    renewal; the two reads must both say "no access" before access is removed).
  - No active `pro` (expiry, refund, `in_billing_retry`, `paused`, transfer away) → the `pro`
    row is **deleted**; history stays in `subscriptions` and the inbox. A null `expires_at`
    (a lifetime product we do not sell) → **no grant**: the row is stored `expired`, a held
    `pro` is revoked, and the alertable error `subscription_null_expiry` is logged; it is a
    store-configuration bug, never an open-ended grant. *(Amended at M7-3 review: the first
    text said `ends_at = fetch + 24 h`, but every daily sweep read would re-grant that
    window, which is an open-ended grant by repetition. Support answers an affected user
    with a D10 comp.)*
  - Plan shown to the user = the subscription that gives `pro` with the latest
    `current_period_ends_at`; otherwise the most recent expired one. `state` ∈ `active`,
    `grace_period`, `billing_retry`, `paused`, `expired`; `will_renew` =
    `auto_renewal_status ∈ {will_renew, will_change_product, has_already_renewed}`.
  - Refund, cancellation, grace and expiry need **no per-event logic**: each event only
    triggers a pull, and the pull says whether `pro` is active and until when.
  - **One RC subscription, one of our users.** The pulled customer's id plus its `aliases`
    are intersected with existing `users` ids. If that set holds **more than one** user (an RC
    alias merge: a patched client with the public SDK key can make an anonymous id aliased to
    one user `logIn` as another, and RC then serves one merged customer for both ids), the
    domain grants `pro` to **none** of them: outcome `conflict_multi_user`, any existing `pro`
    row of those users that points at the customer's subscriptions is revoked, a security
    event `subscription_alias_conflict` is logged (keyed hashes only) and alerts at the first
    occurrence. Support resolves it in RC (runbook `subscriptions.md`); the next pull applies
    the result. Every snapshot reads the customer's aliases
    (`GET …/customers/{id}/aliases`), and the rule (`domain.DecidePull`) runs on every pull:
    sync, sweep, reconcile and the per-user pull after an event. The database backs the rule: `UNIQUE (rc_original_transaction_id) WHERE
    kind = 'pro'` on `entitlements`, so no two users can ever hold the same RC subscription.
  - **Sandbox in production** (D7): granted only to allowlisted users, with
    `pro.ends_at = min(expires_at, read sent at + 24 h)`.
  - `rc_product_id` = the store product id; `rc_original_transaction_id` holds RC's stable
    subscription id (`subscriptions[].id`), documented by `COMMENT ON COLUMN` in M7-1.1
    (no rename: the column is part of a frozen CHECK and has no reader yet).

### D3. Idempotency and ordering

- **Idempotency.** `revenuecat_events.event_id` is the primary key; the insert is
  `ON CONFLICT DO NOTHING` and only the inserting request processes the event. Processing is
  itself idempotent (a pull converges to RC's current state), so a crash between insert and
  `processed_at` is repaired by the reconcile job.
- **RC read outside any transaction.** A sync (webhook, app sync, reconcile) is two steps:
  1. Record `sent_at` = the server clock **immediately before the first byte of the RC
     request is sent**, then read RC with no database connection held (up to ≈ 8 s with
     retries, D8). A flood of slow reads therefore never pins `cc_webhook` connections.
  2. A short `READ COMMITTED` transaction on the cc_webhook pool:
     `pg_advisory_xact_lock(hashtextextended('subscriptions:' || user_id, 0))` → `SET LOCAL
     app.current_user_id` → guarded upsert → `pro` write → audit row (D10) → mark events. No
     network I/O inside; statement timeout 2 s.
- **Monotonic guard.** `subscriptions.rc_state_at` = the read's `sent_at`: a lower bound of the
  RC state the read reflects (anything RC knew before `sent_at` is in the answer). The upsert
  applies only `WHERE excluded.rc_state_at > subscriptions.rc_state_at`, and the `pro` write
  happens only when the upsert applied. A read sent earlier but answered later (slow RC, a
  retry) carries the older `sent_at` and is dropped, so it can never overwrite a read sent
  after it. Response time is never used for ordering.
- **Event timestamps.** `revenuecat_events.event_at` = `event_timestamp_ms`. An event whose
  `event_at + 5 min < subscriptions.rc_state_at` is marked `processed` with outcome
  `superseded` and causes no RC call: a read taken well after the event was generated
  already includes it (the 5-minute margin covers RC-side lag). The worker processes a
  user's pending events in `event_at` order and pulls once per user per run.
- **Unprocessable events** (stored, marked, never retried): `TEST`; an environment this
  deployment does not accept (D7); an `app_user_id` that is not a UUID (RC anonymous id);
  no matching user (another environment's user, or a deleted account). Outcome codes are
  stored on the row, never the reason text from the payload.
- **Transfers and aliases.** The user set for an event = the UUIDs among `app_user_id`,
  `original_app_user_id`, `aliases[]`, `transferred_from[]`, `transferred_to[]` that exist in
  `users`. Each one is pulled under its own lock. **Revocations run before grants**: the
  `transferred_from` users are synced first, then the `transferred_to` users, so the unique
  index never sees the destination before the source lets go. If a grant still hits the
  unique index (`23505`, the holder has not been re-read yet), the use case rolls back, re-pulls
  the **current holder** under the holder's own lock, then retries the grant once; it never
  overwrites or steals the row. A second conflict leaves the grant pending for the reconcile
  job and logs `subscription_holder_conflict`. The multi-user rule (D2) applies to every pull.
  **Transfers go through the same rule** (M7-2 security review R2): the recipients are the
  identity set minus `transferred_from`, plus `transferred_to`; more than one recipient (a
  transfer to two of our users, or an alias naming a third user) is `conflict_multi_user`:
  every matched user is revoked and none is granted.
- **Opaque RC id (considered, not adopted in v1).** Configuring the SDK with a random
  per-user `rc_app_user_id` instead of the users PK would stop a leaked UUID from being used
  with the public key. Not adopted now: user UUIDs are never shown to other users, the merge
  vector is closed by the multi-user rule and the unique index above, and an opaque id needs a
  pre-purchase identity table plus a reverse lookup on every webhook. Revisit if a user id
  ever becomes visible to another user (e.g. delegated access, ADR-0011 consequences).

### D4. Write path and database roles

- The `subscriptions` module owns a second pool logged in as **`cc_webhook`** (separate
  `DATABASE_URL`-style secret, `SUBSCRIPTIONS_DATABASE_URL`). The webhook, the sync's write
  step and the reconcile job write only through it. `cc_app` gets `SELECT` on `subscriptions`
  (own rows, RLS) for `getSubscription`; it never writes `pro` (unchanged P0-11 policy).
- The sync is the one user-triggered write on cc_webhook: the use case sets
  `app.current_user_id` to the **verified principal**, so RLS still confines it to that user's
  rows. The roleguard check (`pgdb.CheckRuntimeRole`) runs on both pools at boot.
- `revenuecat_events` is service-only: no RLS (no user may ever read it), grants to
  `cc_webhook` (INSERT, SELECT, UPDATE of the processing columns) and to definer functions
  only.
- **Inbox data minimization.** The raw body is **not** stored. The row keeps the SHA-256 of
  the HMAC-verified raw bytes (`body_sha256`, for audit and dispute matching) and an
  allowlisted projection: `id`, `type`, `environment`, `app_user_id`, `original_app_user_id`,
  `aliases`, `transferred_from`, `transferred_to`, `event_timestamp_ms`, `expiration_at_ms`,
  `purchased_at_ms`, `grace_period_expiration_at_ms`, `product_id`, `entitlement_ids`, `store`,
  `period_type`, `cancel_reason`, `expiration_reason`. Dropped: `subscriber_attributes`,
  `presented_offering_context`, `country_code`, `currency`, `price`, `price_in_purchased_currency`,
  `takehome_percentage`, `tax_percentage`, `commission_percentage`, `transaction_id`,
  `original_transaction_id` and every field not on the list. A new field joins the list only
  with a named consumer, in a reviewed PR. The resolved existing user ids are stored as
  `user_ids uuid[]` for deletion.
- **Retention and account deletion.** Inbox rows are purged after **90 days** (worker, definer
  function `purge_revenuecat_events(days)`). Account deletion (`deleteMe`, cc_app) calls the
  definer `purge_revenuecat_events_for_user(user_id uuid, user_hash text)` in the deletion
  transaction, after the `users` row is gone (*amended at M7-4.6, security review M7-1 F2;
  migration 0800 replaced the one-argument version*): a row naming **only** the deleted user is
  deleted; a row that also names someone else (another user id in `user_ids`, or another
  UUID-shaped or already pseudonymized id in `app_user_id`, `original_app_user_id`, `aliases`,
  `transferred_from`, `transferred_to`) is kept until the 90-day purge with every spelling of
  the leaver's id replaced by `user_hash`: the keyed user hash the API writes in logs
  (32 lower-case hex; the caller computes it, the database never holds the pepper). Conflict
  and transfer evidence about other users therefore survives a deletion (threat model C2). GIN
  indexes back the lookup: `user_ids` (queried with `@>`) and
  `revenuecat_events_identities_idx` on the helper `revenuecat_event_identities(text, jsonb)`
  (every identity a row names, lower-cased; migration 0900). The audit rows are redacted by `redact_entitlement_audit_for_user(uuid)`.
  The 90-day retention and its purpose (proving and replaying subscription changes) are stated
  in the aviso de privacidad (owner item O4).
- **Reconcile enumeration.** The worker enumerates candidate users with
  `subscription_reconcile_candidates(mode, horizon, since, limit)` (*amended at M7-3 review*;
  migrations 0500, 0600, 1200). It is SECURITY DEFINER, owned by the NOLOGIN
  `cc_worker_definer`, returns user ids only, and orders every list by
  `subscriptions.last_attempt_at NULLS FIRST, user_id`: modes `sweep` (pro holders in `active`
  or `grace_period`), `near_expiry` (D2 b, `horizon` ≤ 24 h) and `reenable` (rows not fully
  read since `since`, the instant the flag came back ON). `subscriptions.last_attempt_at` is
  the later of the last stored full read and the last failed reconcile read;
  `subscriptions.read_failures` counts consecutive failed reads and is reset by the next stored
  read (migration 0600). `subscription_sweep_stats()` gives the sweep its holder count (pacing)
  and oldest `last_full_read_at` (lag). EXECUTE on both is granted to **`cc_worker` only**, on
  the worker's own pool, so the API's cc_webhook pool (which the user-triggered sync also
  uses) cannot list users. The worker then writes each user's state through its cc_webhook
  pool, like the webhook, which uses two definers of its own: `subscription_existing_users(uuid[])`
  (which pulled ids are our users) and `subscription_pro_holder(text)` (the current holder of
  an RC subscription id), migration 0400.
- **Deployment marker.** `deployment_marker` (migration 1100) holds one row per database naming
  its environment (`local`, `dev`, `staging`, `production`). Only `cc_owner` writes it, after
  migrations, in each shared database; only `cc_comp_admin` reads it. The comp CLI (D10) takes
  its environment from this row, never from the operator's `APP_ENV`, and refuses an unmarked
  shared database.
- **Superseded objects.** The first enumeration design, `subscription_reconcile_users(mode,
  horizon, after_user_id, limit)` with its `user_id` keyset index `subscriptions_daily_sweep_idx`,
  and the intermediate sweep indexes `subscriptions_stalest_active_idx` (0500) and
  `subscriptions_attempt_active_idx` (0600) were left by expand-only migrations and are dropped
  by the contract migration 1300 (M7 epic gate M1). Safe in one step: the module had never
  shipped. The sweep plans on `subscriptions_attempt_holder_idx` (1200).

### D5. Webhook authentication and secret rotation

- **Two checks, both required in every environment except `dev`** (RC can sign any webhook
  integration, and recomputes `t` and `v1` on every delivery attempt, retries included, so the
  5-minute window never breaks RC's retry schedule):
  1. `Authorization: Bearer <secret>` compared in constant time (`crypto/subtle`) against
     the current value and, during a rotation, the previous one
     (`REVENUECAT_WEBHOOK_AUTH`, `REVENUECAT_WEBHOOK_AUTH_PREVIOUS`). This is the
     contract's `revenueCatWebhookSecret` scheme, registered as its router authenticator.
  2. `X-RevenueCat-Webhook-Signature` HMAC-SHA256 over `"<t>.<raw body>"` with
     `REVENUECAT_WEBHOOK_SIGNING_SECRET`, compared with `hmac.Equal`, rejecting `|now − t| > 5 min`.
     Verified on the raw bytes before JSON parsing. The header parser is strict: at most 256
     characters, comma-separated `key=value` pairs, **exactly one** `t` (decimal Unix
     seconds), **one or more** `v1` (64 lowercase hex characters each; a match on any `v1`
     passes, which also covers RC sending several during its own key changes), and any
     duplicate `t`, unknown key, empty value or malformed pair → `401`.
  Both failures answer the same `401` (no oracle on which check failed). In `dev` the fake
  (D9) signs with a generated secret; a missing secret outside `dev` is a boot failure.
- **Rotation** (runbook `subscriptions.md`, scheduled every 180 days and on any suspected
  leak):
  - *Bearer:* add the new value as `…_AUTH` and move the old one to `…_PREVIOUS` (new Cloud
    Run revision) → change the header value in RC → after 24 h, remove `…_PREVIOUS`.
    Zero failed deliveries.
  - *Signing secret:* RC invalidates the old secret on rotation, so there is a short window.
    Rotate in RC → add the version in Secret Manager → deploy the revision (minutes).
    Deliveries refused meanwhile are retried by RC for ≈ 80 min, and the reconcile job plus
    the app's sync cover anything later. No data is lost; the window is documented.
  - *RC v2 secret key:* create the new key in RC → add the Secret Manager version → deploy →
    revoke the old key in RC.
- **No bearer-only mode exists.** `REVENUECAT_WEBHOOK_SIGNING_SECRET` is required at boot
  outside `dev`; there is no flag, config or code path that skips the HMAC check.
- **Secret access.** Each secret has its own Secret Manager accessor binding per consuming
  service account; no service account holds a project-level `roles/secretmanager.secretAccessor`
  (a Terraform test asserts it). The API and the worker run as **different service accounts**:
  the API reads the webhook bearer and signing secrets, the RC v2 key and both DSNs; the worker
  reads the RC v2 key and both DSNs, and never the webhook secrets.

### D6. Response semantics of the webhook

| Situation | Answer | Why |
|---|---|---|
| Authenticated, valid, stored (processed, superseded, skipped or pull failed) | `200` | The event is durable in our inbox; our own retry (D2) is longer and better observed than RC's 80-minute window |
| Duplicate `event.id` | `200` | Idempotent no-op |
| Bad or missing secret or signature, stale signature timestamp | `401` | Same body for every cause |
| Malformed JSON or missing `event.id` / `type` / `app_user_id` / `event_timestamp_ms` | `400` | Nothing to store |
| Body over 64 KiB | `413 payload_too_large` | Bounded memory |
| Database unavailable (cannot store) | `503 upstream_unavailable` | Only case where RC must retry |
| `module_subscriptions` OFF | `404` | Hidden module (ADR-0001). RC retries then stops; D1 re-enable reconcile repairs |

This replaces "503 when RC down" in the earlier PLAN row M7-05: with a durable inbox a `503`
would only duplicate our own retry.

### D7. Sandbox vs production

- One RC project with two webhook integrations: **staging** receives `SANDBOX` only;
  **production** receives `PRODUCTION` **and** `SANDBOX`, because Apple App Review buys in the
  sandbox against the production backend.
- `REVENUECAT_ACCEPTED_ENVIRONMENTS` is enforced by the handler too (defense in depth):
  staging `SANDBOX`, production `PRODUCTION,SANDBOX`, dev `SANDBOX` (fake). An event or a
  pulled subscription from another environment is ignored.
- A sandbox subscription in production is stored with `environment = 'sandbox'` and shown as
  `sandbox: true` in the contract (QA only). **Amended (M7-2 security review R3, owner
  decision):** in production (`APP_ENV=production`) a sandbox subscription **never grants
  `pro` unless the user is on the reviewer / tester allowlist**
  (`REVENUECAT_SANDBOX_ALLOWED_USERS`, keyed hashes of user ids, non-secret env); an
  allowlisted user's `pro.ends_at` is capped at `min(expires_at, sent_at + 24 h)` (D2).
  Outside production a sandbox subscription grants with the same 24 h cap. The cap is a domain
  constant: it applies with no configuration (a configured value can only shorten it), and the
  domain's zero-value sandbox policy denies, so a caller that never decides fails closed. Metric
  `subscriptions_sandbox_active{env="production"}` alerts above 5, and **any** production
  sandbox row whose user is not on the allowlist (it grants nothing) raises a security alert.
- Staging and production use different RC v2 secret keys (least privilege per environment,
  `customer_information:customers:read` only; `read_write` only if the Should-tier customer
  deletion M7-4.4 ships).

### D8. RevenueCat down

- The access policy never calls RC, so reads and writes keep working. The **last known
  entitlement is kept until its own `ends_at`** and never extended: at expiry the user falls
  to read-only (fail closed; data is never touched).
- The RC client: 3 s timeout per call, at most 2 attempts on network errors, `429` and `5xx`,
  full-jitter backoff honouring `Retry-After` (capped at 2 s on the request path), and an
  in-process circuit breaker (open after 5 consecutive failed attempts, so a failed read and its retry count twice; half-open after 30 s).
- **What counts as a breaker failure:** only transport errors, timeouts and `5xx`. A `429` is
  rate limiting, not an outage: it is retried per `Retry-After` and reported, never counted. A
  `404` on the customer means "RC does not know this user" and maps to state `none`, a
  success. Any other `4xx` (401/403: bad key) is a configuration error: it pages, and does not
  open the breaker either, so one misbehaving path cannot block every user.
- **Shared RC budget.** All RC reads (API instances and worker) draw from one token bucket in
  Postgres (ADR-0005 store), key `revenuecat_v2`, self-capped at 432 rpm (90 % of 480) with
  shares: webhook processing and backlog / near-expiry reconcile **reserved ≥ 216 rpm**, app
  sync **≤ 96 rpm** in total (beyond it: `429 rate_limited` with `Retry-After`), daily sweep
  **≤ 120 rpm** (D2). Sync spam from many trial accounts can exhaust only the sync share; it
  can neither open the breaker nor starve webhooks.
  - **Roles (M7-2 review).** The buckets live in `rate_limit_buckets` and `rate_limit_take` is
    `SECURITY INVOKER`. Migration `20261220000300_revenuecat_budget_roles` grants it with
    scope-limited RLS policies: `cc_worker` may spend `revenuecat_v2`, `_sweep` and `_reserved`
    (sweep, reconcile); `cc_webhook` may spend `revenuecat_v2` and `_reserved` (webhook
    processing); `cc_app` already could. Integration test per role. Every process builds the
    store with the same rate-limit secret, so the keys (and the buckets) are shared.
  - **Conscious deviations, accepted.** The reserved share is a hard **cap** of 216 rpm shared by
    webhook and reconcile, not a floor; a reconcile burst can therefore delay webhooks within
    that class (both converge through pulls). Idle sync or sweep capacity is not borrowable. A
    class token is spent before the global one, so a global denial wastes one class token.
    A snapshot costs at least three reads (customer, aliases, subscriptions), so the sweep
    coverage in Consequences is a third of the per-read figure.
- Webhook with RC down → `200`, event left unprocessed for the reconcile job. Sync with RC
  down → `503 upstream_unavailable`; the app keeps showing the last `getSubscription` and
  offers "Reintentar". The purchase itself is safe in the store and in RC.
- Accepted risk: a renewal that lands during a long RC outage shows read-only until RC is
  back (alert `revenuecat_unavailable` after 5 min of open breaker; runbook step: none needed
  besides watching the reconcile backlog; an operator may grant a temporary `comp` per D10).

### D9. No new backend dependency; a fake RevenueCat

- The RC client is `net/http` + `encoding/json`; the webhook check is `crypto/hmac` +
  `crypto/sha256` + `crypto/subtle`. No RC Go SDK exists that we would want, and none is added.
- `internal/subscriptions/infra/rcfake`: an `httptest`-based fake of the v2 subset (customer,
  active entitlements, subscriptions; scripted `429`, `5xx`, latency) plus a signed-webhook
  emitter. Used by unit, integration and contract tests, by k6, and in `dev` with
  `REVENUECAT_MODE=fake` (refused unless `APP_ENV=dev`, the `AI_PROVIDER=fake` rule).
- **The RC endpoint is not configurable in `live` mode.** The base URL
  `https://api.revenuecat.com/v2` is a constant in `rcv2`; there is no `REVENUECAT_BASE_URL`
  variable. Only `REVENUECAT_MODE=fake` (dev) points the client at the fake, and tests inject
  the `httptest` URL through the constructor, not through config. A configurable base URL
  would be a switch to "grant `pro` to anyone"; it does not exist.
- `cmd/rcfake` (and its `POST /_fake/purchase` control endpoint) is a dev-only binary: it is
  not built by the production `Dockerfile` (which builds `api`, `worker`, `migrate` only),
  refuses to start unless `APP_ENV=dev`, and a CI check fails if an image layer or the
  Terraform workload list contains it.

### D10. Comped entitlements

- `comp` stays the operator path for demos, QA, App Review and support goodwill. A new CLI
  `cmd/comp` (`grant -user <uuid> -until <date> -reason <text>`, `revoke -user <uuid>
  -reason <text>`, `list`).
- **Operator identity from the authenticated login.** The CLI connects as the **operator's own
  database login**: in shared environments a Cloud SQL IAM database user (the operator's
  Google identity, through the Cloud SQL Auth Proxy with IAM authentication); locally, the
  developer's compose login. That login is a member of a new NOLOGIN role `cc_comp_admin`
  (`SET ROLE`), which has the comp policy (`kind = 'comp'`, context user only; it replaces
  the use of `cc_owner` for comps). The operator recorded anywhere is PostgreSQL's
  `session_user`, never `$USER`, an environment variable or a flag.
- **Production guard.** The CLI is a dry run by default: it prints the effect (user, kind,
  until, environment) and writes nothing. Writing needs `-apply`. When the target is not
  local (`APP_ENV` is not `dev`, or the DSN host is not a loopback address) it also needs
  `-confirm=<environment name>` typed exactly (`staging`, `production`), matching `APP_ENV`;
  a mismatch or absence refuses. `-until` is required and at most 365 days ahead.
  `-forever` (open-ended) is refused in staging and production unless a **second** typed
  confirmation `-confirm-forever=<target user uuid>` is given together with the reason.
  `list` shows every comp, open-ended ones first.
- **Durable, append-only audit in the same transaction.** New table `entitlement_audit`
  (`id`, `at`, `action` ∈ `granted`, `updated`, `revoked`, `kind` ∈ `pro`, `comp`, `user_id`
  without FK so the row survives account deletion, `until`, `operator` = `session_user`,
  `source` ∈ `comp_cli`, `revenuecat`, `account_deletion`, `reason`). It is written by an
  `AFTER INSERT OR UPDATE OR DELETE` trigger on `entitlements` for `pro` and `comp` rows, so
  the audit row commits or rolls back with the change, including cascades from account
  deletion. The trigger function is SECURITY DEFINER, owned by a NOLOGIN audit role; no
  runtime or operator role has INSERT, UPDATE or DELETE on the table (append-only by
  construction); `cc_comp_admin` may SELECT it. A comp write without a reason (`SET LOCAL
  app.audit_reason`, 3–200 characters) is refused by the trigger. Retention: 2 years, purged
  by a worker definer function. On account deletion the same transaction replaces that user's
  audit `reason` texts with `redacted` through a definer function (the only UPDATE path), so
  free text does not outlive the account.
- **Logging.** The log lines `comp_granted` / `comp_revoked` stay as a secondary signal with
  the operator, the **keyed hash** of the user id (like every other M7 log line) and the
  expiry; **never the reason text** (free text may hold personal data) and never the email.
- The `entitlements.comp_reason` column of the first draft is dropped from the design: the
  reason lives only in `entitlement_audit`.
- The App Review demo account uses `comp` only if the reviewer cannot complete a sandbox
  purchase; the default is a plain trial account so the reviewer sees the paywall.

### D11. Prices and products never in code

- The paywall reads RC offerings through the SDK (current offering, its packages, store
  price strings). The backend never stores or serves prices. Product ids follow
  `cc_pro_weekly`, `cc_pro_monthly`, `cc_pro_yearly`, all in one subscription group / base
  plan set, all mapped to entitlement `pro`. The period in our contract comes from the
  product id → period map held in config (`REVENUECAT_PRODUCT_PERIODS`), validated at boot;
  an unknown product is stored with `period = null` in the row and logged (never a crash).
- No store intro offers and no store free trials (PRD §7: one trial only, ours).

### D12. Mobile SDK behind a port

- `purchases_flutter` is pinned in ADR-0001 (10.15.2) but **installing it is an owner
  decision** (third-party install). The app defines a `PurchasesGateway` port
  (configure / logIn / offerings / purchase / restore); the UI, the purchase flow and their
  tests run against `FakePurchasesGateway` until the owner approves the SDK, after which
  `RevenueCatPurchasesGateway` is a single adapter. The SDK is configured with
  `appUserID = <our user UUID>` after sign-in and `logIn(uuid)` on account switch; it is
  never left on an anonymous id, and the paywall is unreachable while signed out.
- The app never calls `collectDeviceIdentifiers`, `setEmail`, `setDisplayName`,
  `setPhoneNumber` or `setAttributes` (no personal data to RC); an import check in M7-5.5
  fails the build if the adapter references them.

## Consequences

- Positive: the write path keeps zero network calls; payload forgery and replay cannot grant
  access (state comes only from authenticated RC reads); ordering bugs reduce to one
  monotonic guard; RC outages degrade to "renewals wait", never to "app down".
- Positive: refunds, cancellations, billing grace and transfers need no per-event code; new RC
  event types need none either (they are stored and trigger a pull).
- Positive: one RC subscription can never back two of our users (unique index + multi-user
  rule); a lost revocation is caught within 24 h on any plan length (daily sweep); every
  `pro` / `comp` change leaves an append-only audit row in its own transaction.
- Negative: one RC REST call per event and per sync, plus the daily sweep (one read per
  active `pro` user per day; each read costs ≥ 3 RC requests: customer, entitlements and
  aliases). With the shares of D8, the sweep covers up to ≈ 57 k active users per day at
  120 rpm; beyond that, the sweep period stretches past 24 h and the alert
  on sweep lag fires (revisit then: RC exports or a larger RC rate limit). Webhook capacity
  stays ≥ 216 rpm (≈ 4.3 k events/hour at ≥ 3 requests per read), far above launch volume; alert at 50 % of the bucket.
- Negative: a support step exists for alias conflicts (`conflict_multi_user`): the affected
  users stay without `pro` until support resolves it in RC.
- Negative: a second runtime pool in the API and the worker, a separate worker service
  account, one more operator role (`cc_comp_admin`, IAM database users) and the audit table;
  the role guard and Terraform grow accordingly.
- Negative: the signing-secret rotation has a short, retried failure window (D5).
- Follow-ups: account-deletion → RC customer deletion (Should, M7-4.4); revisit the bearer check
  (keep HMAC) if RC deprecates the Authorization header; revisit the opaque RC id (D3); revisit D7 if Apple changes App Review.
- Superseded wording: PLAN-control-contable rows M7-01..M7-15 are replaced by
  PLAN-subscriptions; c4.md's sequence diagram (`GET /v1/subscribers`, v1 API) is updated to
  REST v2 by M7-7.4.
