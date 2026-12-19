# ADR-0019 — Subscriptions through RevenueCat: source of truth, ingestion and failure modes

| Field | Value |
|---|---|
| Status | **Proposed** (2026-12-19, M7-0.1). Accepted when the owner approves [PLAN-subscriptions.md](../project-specs/PLAN-subscriptions.md) |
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
  `revenuecat_events` inbox with the raw payload → process inline (D3) within a 10 s
  budget → `200`. A duplicate `event.id` is a `200` no-op.
- **Post-purchase sync** `POST /v1/subscription/sync`: the app calls it after a purchase or a
  restore. It pulls RC for the **authenticated principal only** (the user id comes from the
  token, never from the body) through the same upsert path, then answers the refreshed
  `SubscriptionStatus`.
- **Reconcile job** (worker, leader-elected, every 5 min): (a) retries unprocessed inbox
  events with exponential backoff and jitter (1 min → 1 h, give up and alert after 48 h);
  (b) re-reads users whose `pro.ends_at` falls in the next 6 h or passed in the last 24 h
  while `will_renew` was true (a renewal webhook may be late); (c) after a flag re-enable,
  re-reads every non-`none` row once. No blanket polling.
- **State mapping** (domain, pure, table-tested):
  - `pro.ends_at` = `active_entitlements[pro].expires_at` (RC already extends it through the
    store's billing grace). Several store subscriptions (iOS + Android): the latest expiry wins.
    A subscription that maps to `pro` with `gives_access = true` and a future period end also
    counts (RC's active-entitlement list has been reported empty for moments around a
    renewal; the two reads must both say "no access" before access is removed).
  - No active `pro` (expiry, refund, `in_billing_retry`, `paused`, transfer away) → the `pro`
    row is **deleted**; history stays in `subscriptions` and the inbox. A null `expires_at`
    (a lifetime product we do not sell) → `ends_at = fetch + 24 h` and an error log; it is a
    store-configuration bug, never an open-ended grant.
  - Plan shown to the user = the subscription that gives `pro` with the latest
    `current_period_ends_at`; otherwise the most recent expired one. `state` ∈ `active`,
    `grace_period`, `billing_retry`, `paused`, `expired`; `will_renew` =
    `auto_renewal_status ∈ {will_renew, will_change_product, has_already_renewed}`.
  - Refund, cancellation, grace and expiry need **no per-event logic**: each event only
    triggers a pull, and the pull says whether `pro` is active and until when.
  - `rc_product_id` = the store product id; `rc_original_transaction_id` holds RC's stable
    subscription id (`subscriptions[].id`), documented by `COMMENT ON COLUMN` in M7-1.1
    (no rename: the column is part of a frozen CHECK and has no reader yet).

### D3. Idempotency and ordering

- **Idempotency.** `revenuecat_events.event_id` is the primary key; the insert is
  `ON CONFLICT DO NOTHING` and only the inserting request processes the event. Processing is
  itself idempotent (a pull converges to RC's current state), so a crash between insert and
  `processed_at` is repaired by the reconcile job.
- **Serialization.** Every write for a user (webhook, sync, reconcile) runs in one
  `READ COMMITTED` transaction on the cc_webhook pool that first takes
  `pg_advisory_xact_lock(hashtextextended('subscriptions:' || user_id, 0))` and sets
  `app.current_user_id` with `SET LOCAL`. Two deliveries for the same user cannot interleave.
- **Monotonic guard.** `subscriptions.rc_state_at` is the instant of the RC read the row
  reflects. The upsert applies only `WHERE excluded.rc_state_at > subscriptions.rc_state_at`;
  an older read that commits late is dropped, so a slow pull can never overwrite a newer one.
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
  `users`. Each one is pulled under its own lock, so a `TRANSFER` revokes the source and
  grants the destination.

### D4. Write path and database roles

- The `subscriptions` module owns a second pool logged in as **`cc_webhook`** (separate
  `DATABASE_URL`-style secret, `SUBSCRIPTIONS_DATABASE_URL`). The webhook, the sync's write
  step and the reconcile job write only through it. `cc_app` gets `SELECT` on `subscriptions`
  (own rows, RLS) for `getSubscription`; it never writes `pro` (unchanged P0-11 policy).
- The sync is the one user-triggered write on cc_webhook: the use case sets
  `app.current_user_id` to the **verified principal**, so RLS still confines it to that user's
  rows. The roleguard check (`pgdb.CheckRuntimeRole`) runs on both pools at boot.
- `revenuecat_events` is service-only: no RLS (no user may ever read it), grants to
  `cc_webhook` (INSERT, SELECT, UPDATE of the processing columns) and to the worker's
  definer purge function only. Retention: 90 days, then purged by the worker.
- The worker's reconcile job runs on the cc_webhook pool too (it is the only role allowed to
  write `pro`); it enumerates candidate users through one `SECURITY DEFINER` function owned by
  a NOLOGIN definer role that returns user ids only (the `withholding_backfill_users()`
  pattern).

### D5. Webhook authentication and secret rotation

- **Two checks, both required in staging and production:**
  1. `Authorization: Bearer <secret>` compared in constant time (`crypto/subtle`) against
     the current value and, during a rotation, the previous one
     (`REVENUECAT_WEBHOOK_AUTH`, `REVENUECAT_WEBHOOK_AUTH_PREVIOUS`). This is the
     contract's `revenueCatWebhookSecret` scheme, registered as its router authenticator.
  2. `X-RevenueCat-Webhook-Signature` HMAC-SHA256 over `"<t>.<raw body>"` with
     `REVENUECAT_WEBHOOK_SIGNING_SECRET`, compared with `hmac.Equal`, rejecting `|now − t| > 5 min`.
     Verified on the raw bytes before JSON parsing.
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
- If the owner's RC plan does not offer HMAC signing, bearer-only is accepted for launch by
  an amendment of this ADR, not silently (`REVENUECAT_WEBHOOK_SIGNING_SECRET` stays required
  until then).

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
- A sandbox subscription in production is stored with `environment = 'sandbox'`, shown as
  `sandbox: true` in the contract (QA only), and counted by the metric
  `subscriptions_sandbox_active{env="production"}` with an alert above 5. Store sandboxes
  renew on an accelerated clock, so such access is short-lived by construction.
- Staging and production use different RC v2 secret keys (least privilege per environment,
  `customer_information:customers:read` only; `read_write` only if the Should-tier customer
  deletion M7-4.4 ships).

### D8. RevenueCat down

- The access policy never calls RC, so reads and writes keep working. The **last known
  entitlement is kept until its own `ends_at`** and never extended: at expiry the user falls
  to read-only (fail closed; data is never touched).
- The RC client: 3 s timeout per call, at most 2 attempts on network errors, `429` and `5xx`,
  full-jitter backoff honouring `Retry-After` (capped at 2 s on the request path), and an
  in-process circuit breaker (open after 5 consecutive failures, half-open after 30 s).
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

### D10. Comped entitlements

- `comp` stays the operator path for demos, QA, App Review and support goodwill. A new CLI
  `cmd/comp` (`grant -user <uuid> -until <date> -reason <text>`, `revoke -user <uuid>`)
  connects as `cc_owner` through `cmd/internal/ownerdb`, sets the user context and writes the
  row the existing `entitlements_owner_comp` policy allows. `-until` is required and at most
  365 days ahead; open-ended comps are allowed only with `-forever` and are listed by
  `cmd/comp list`.
- Audit: a nullable `comp_reason` column (`CHECK` 3–200 characters, required for `comp`,
  null otherwise) and a structured log line `comp_granted` / `comp_revoked` with operator,
  user id and expiry, never the email.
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

## Consequences

- Positive: the write path keeps zero network calls; payload forgery and replay cannot grant
  access (state comes only from authenticated RC reads); ordering bugs reduce to one
  monotonic guard; RC outages degrade to "renewals wait", never to "app down".
- Positive: refunds, cancellations, billing grace and transfers need no per-event code; new RC
  event types need none either (they are stored and trigger a pull).
- Negative: one RC REST call per event and per sync; at 480 rpm this caps us near
  20 k events/hour per project, far above launch volume (alert at 50 % of the limit).
- Negative: a second runtime pool and secret in the API; the role guard and Terraform grow
  by one entry each.
- Negative: the signing-secret rotation has a short, retried failure window (D5).
- Follow-ups: account-deletion → RC customer deletion (Should, M7-4.4); revisit HMAC-only
  auth if RC deprecates the Authorization header; revisit D7 if Apple changes App Review.
- Superseded wording: PLAN-control-contable rows M7-01..M7-15 are replaced by
  PLAN-subscriptions; c4.md's sequence diagram (`GET /v1/subscribers`, v1 API) is updated to
  REST v2 by M7-7.4.
