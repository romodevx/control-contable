# MODULE-subscriptions — M7 Subscriptions (`module_subscriptions`)

Status: **Built and proven against fakes (2026-12-19); not live** (owner-gated items open, see §8) · Owner: PM · Date: 2026-12-19 · MoSCoW: **Must** · Depends on: M1, P0 access policy ·
Sources: [PLAN-subscriptions.md](PLAN-subscriptions.md) §§1–4, 8, 10 ·
[PRD.md](PRD.md) §§2, 7–8 · [ADR-0019](../adr/0019-subscriptions-revenuecat.md) ·
[threat-model-M7-subscriptions.md](../security/threat-model-M7-subscriptions.md) ·
Module page: [docs/modules/subscriptions.md](../modules/subscriptions.md) · Runbook: [subscriptions.md](../runbooks/subscriptions.md)

## 1. Scope

RevenueCat (RC) is the store-billing integration for weekly, monthly and yearly plans. The
authenticated user's UUID is the RC App User ID. The store sheet and RC SDK handle purchase,
restore and cancellation; the backend reads current state from RC and is the only authority
that grants or removes `pro`. One subscription covers every taxpayer managed by that user.
The module never cancels or refunds a purchase and never deletes data when access ends.

`module_subscriptions` starts OFF. When OFF, all three operations answer `404 not_found` before
authentication, body parsing or rate limiting. Trial and existing `pro`/`comp` access policy
behavior continues unchanged; operators can grant `comp` independently of this flag.

## 2. Operations

| Operation | Endpoint | Contract |
|---|---|---|
| `getSubscription` | `GET /v1/subscription` | Authenticated status read; 600 reads/hour per user |
| `syncSubscription` | `POST /v1/subscription/sync` | Authenticated pull after purchase/restore; required `Idempotency-Key`; 30 syncs/hour per user and shared RC sync budget |
| `receiveRevenueCatWebhook` | `POST /v1/webhooks/revenuecat` | RevenueCat bearer secret plus HMAC signature; no user JWT or user principal; 64 KiB body limit and 300 requests/minute per client at the edge |

The API contract is OpenAPI 3.1 in `docs/api/openapi.yaml`, contract 0.22.0. `AccessSummary` is
the existing frozen component also returned by `getMe` and `getDashboard`.

## 3. Domain rules

### 3.1 Source of truth and access

- The SDK and webhook are signals to synchronize. Only a RevenueCat REST v2 customer read can
  create, update or remove `pro`; the webhook body never grants access.
- Sync uses the authenticated JWT subject as the customer id. A request body is forbidden.
  RC reads happen before and outside the short database transaction. `rc_state_at` records the
  request-sent instant; a state write applies only if that instant is newer than the stored
  value.
- `active` and `grace_period` grant `pro` until the finite `expires_at` returned by RC. Billing
  retry, paused, expired and no entitlement do not grant `pro`. Refund, expiry, billing issue,
  cancellation, product change and transfer all trigger a fresh pull; no event-type branch
  invents entitlement state.
- A store cancellation only disables renewal. Access remains until RC says it ends. Refund or
  lapse returns the user to read-only; records remain available and are never deleted.
- Known products map through `REVENUECAT_PRODUCT_PERIODS` to `weekly`, `monthly` or `yearly`.
  An unknown product can be shown with `period: null`; it cannot create a client-invented plan.
- Only accepted `SANDBOX` / `PRODUCTION` environments can grant. In production
  (`APP_ENV=production`) a sandbox subscription **never** grants `pro` unless the user is on the
  keyed-hash allowlist `REVENUECAT_SANDBOX_ALLOWED_USERS`; an allowlisted user's sandbox access
  is capped at 24 hours from the RC read. Outside production, sandbox access is allowed with the
  same 24 h cap. The cap is a domain constant and applies even when no cap is configured. The
  RC base URL is fixed in code; no base-URL setting is accepted (the only override is a
  constructor argument for `cmd/rcfake`, refused unless `APP_ENV=dev`).
- If RC's customer id and aliases resolve to multiple existing app users, no user receives
  `pro`; existing `pro` rows backed by those subscriptions are revoked and the security outcome
  is `conflict_multi_user`. The rule runs on **every** pull (sync, sweep, reconcile and the
  per-user pull after an event; `domain.DecidePull`), because every snapshot carries the
  customer's aliases. A unique partial index independently enforces one RC subscription id per
  `pro` entitlement. `TRANSFER` revokes source users before granting destination users; a
  transfer to two or more of our users, or an event whose identity set (minus the transfer
  sources) names more than one user, grants none and is `conflict_multi_user`.
- `comp` is a separately audited operator entitlement. It does not change RC state and is not
  removed by an RC pull. Trial, `pro`, and `comp` continue to use the existing access policy.
- Sync idempotency is per caller and key for 24 hours. A retry with the same key returns the
  stored status without another RC read. A new key reads RC. Replays converge, so sync never
  returns `409`.
- Inbox rows store an explicit allowlisted projection and the SHA-256 of the verified body,
  never the raw body. Duplicates by `event.id` are no-ops. `TEST`, unaccepted environments,
  anonymous/non-UUID ids and unknown users are stored as terminal skip outcomes. Pending
  events are retried by the worker. Inbox data is purged after 90 days and during account
  deletion.
- RC unavailability does not remove current `pro` before its recorded end. Sync returns
  `503 upstream_unavailable`; a valid webhook is accepted and retried. A daily reconciliation
  re-reads every active `pro` user within 24 hours, including when a revocation webhook is lost.

### 3.2 Event outcomes

| Outcome | Meaning | Retry |
|---|---|---|
| `processed` | Current RC state was pulled and applied | No |
| `superseded` | A newer RC read was already stored | No |
| `skipped_test` | RevenueCat `TEST` event | No |
| `skipped_environment` | Event environment is not accepted by this deployment | No |
| `skipped_anonymous` | RC app user id is not a UUID | No |
| `skipped_unknown_user` | No event id resolves to an existing app user | No |
| `conflict_multi_user` | Customer id and aliases resolve to multiple app users; no `pro` is granted | No; alert and support resolution |
| `failed_upstream` | RC read failed transiently | Yes, through the inbox worker |

Duplicate event ids do not create a second inbox row or cause a second pull. Outcomes and
security logs contain no raw payload or unkeyed user id.

### 3.3 Configuration

API and worker validate the module configuration at boot. With no subscriptions settings and no
secrets, both processes start with the module unconfigured; this supports a flag-OFF deployment.
Once configured, `REVENUECAT_MODE` is `live` (default) or `fake`; `fake` is accepted only in
`APP_ENV=dev`. Live mode requires `SUBSCRIPTIONS_DATABASE_URL` and `REVENUECAT_API_KEY` for
both API and worker. API also requires `REVENUECAT_WEBHOOK_AUTH`; it requires
`REVENUECAT_WEBHOOK_SIGNING_SECRET` outside `dev`. The worker never receives either webhook
secret.
`REVENUECAT_PROJECT_ID`, `REVENUECAT_ACCEPTED_ENVIRONMENTS`,
`REVENUECAT_PRODUCT_PERIODS`, `REVENUECAT_ENTITLEMENT_ID` and
`REVENUECAT_SANDBOX_ALLOWED_USERS` are environment settings. During bearer rotation,
`REVENUECAT_WEBHOOK_AUTH_PREVIOUS` may also be supplied. Product-period entries are unique
`product_id=weekly|monthly|yearly` pairs. The sandbox allowlist contains keyed user-id hashes:
each entry must be exactly 32 lowercase hex characters (config refuses anything else, such
as a pasted raw user id). Outside `dev`, `REVENUECAT_WEBHOOK_AUTH` and `…_PREVIOUS` must be at
least 32 bytes and differ from each other.

**User hash and its pepper.** The hash in logs and in the allowlist is
`HMAC(HMAC(PUSH_TOKEN_INDEX_PEPPER, "control-contable/subscriptions/user-hash/v1"), lower(user_id))`,
first 32 hex characters (domain-separated from the push token index; a dedicated key is not
required, security review M7-3). Consequences for operators:
- **Rotating `PUSH_TOKEN_INDEX_PEPPER` changes every user hash.** The sandbox allowlist then
  silently stops matching (fail closed: the App Review demo account loses sandbox `pro`), and
  log correlation across the rotation breaks. Rotate the pepper and recompute the allowlist
  in the same change (runbooks/key-rotation.md).
- To get a user's hash without the pepper: sign the account in on a sandbox build and buy;
  production logs `subscription_sandbox_not_allowlisted` with its `user_hash`.
- Pull-path alias conflicts are logged (hashes), not persisted: the conflict investigation
  step depends on log retention of at least 90 days, or on the inbox rows of the event path.

### 3.4 RevenueCat REST v2 field mapping

Sources (RevenueCat REST API v2 reference):
[customer](https://www.revenuecat.com/docs/api-v2/customer) (get a customer,
`active_entitlements`, list aliases),
[customer resources](https://www.revenuecat.com/docs/api-v2/customer/resources) (list a
customer's subscriptions),
[subscription](https://www.revenuecat.com/docs/api-v2/subscription) (entitlements of a
subscription, `lookup_key`),
[subscription data model](https://www.revenuecat.com/docs/api-v2/subscription-data-model),
and for grace:
[how grace periods work](https://www.revenuecat.com/docs/subscription-guidance/how-grace-periods-work),
[Google Play renewal extensions](https://www.revenuecat.com/docs/customers/google-play-renewal-extensions),
[external purchases: billing issues and grace](https://www.revenuecat.com/docs/web/external-stores/external-purchases-api/subscription-integration).

One snapshot is, in order and each list bounded to ten pages of `limit=100` on the fixed
origin (`next_page` must keep the scheme and host, carry no userinfo and stay under
`/v2/projects/`; redirects are never followed):

1. `GET /projects/{project_id}/customers/{customer_id}`: `active_entitlements.items[]`
   (`entitlement_id`, the opaque `entl…` id, and `expires_at` ms or null), following
   `active_entitlements.next_page`. A `404` here means state `none`.
2. `GET …/customers/{customer_id}/aliases`: `items[].id`, following `next_page`. RC lists the
   customer's own id among them. The ids feed the multi-user rule on every pull.
3. `GET …/customers/{customer_id}/subscriptions`: per item `id`, `product_id`, `status`,
   `gives_access`, `ends_at`, `auto_renewal_status`, `environment` (`production` |
   `sandbox`), `store`, `management_url`, `pending_changes.product.id`, and
   `entitlements.items[]` (`id`, `lookup_key`, `state`), following `entitlements.next_page`.
   A `404` on the first page means `none`; a `404` on any later page (or on aliases or an
   entitlement page) is an error that is retried, so a partial read never revokes a paying
   user.

A snapshot therefore costs at least three budget tokens (more with pagination); the D8 sweep
capacity estimate in ADR-0019 is per read and shrinks accordingly.

Mapping rules:

- **Entitlement.** A subscription counts for `pro` when one of its entitlements with
  `state = active` has `lookup_key` equal to `REVENUECAT_ENTITLEMENT_ID` (whose value is the
  RC **lookup_key**, e.g. `pro`, never the opaque `entl…` id).
- **Status.** `active` and `trialing` → `active`; `in_grace_period` → `grace_period`;
  `in_billing_retry` → `billing_retry`; `paused` → `paused`; `expired`, `unknown`,
  `incomplete` and any future status → `expired` (never grants). Access additionally requires
  `gives_access = true` and a finite access end after the read.
- **Access end.** `ends_at` (end of the latest billing period; null never grants). During
  `in_grace_period` with `gives_access = true`, RC documents that a period's grace deadline
  counts as that period's end for the entitlement expiry, and that access continues through
  grace only once the store reports it. The adapter therefore takes the grace deadline from
  the customer's `active_entitlements[].expires_at` for the subscription's entitlements
  (`Subscription.GracePeriodExpiresAt`); the domain grants until that deadline, bounded at
  30 days past `ends_at`. With no active entitlement (for example the Google Play lapse before
  the store extends the period) a grace subscription whose `ends_at` has passed does not grant
  (fail closed). If several entitlements of one subscription are active, the latest deadline is
  used; the 30-day bound limits any over-extension.
- `pending_changes.product.id` is recorded; the current `product_id` stays authoritative until
  the change applies. Only `app_store` and `play_store` grant.
- Sandbox: see §3 (production allowlist, 24 h cap).

The project API key must grant both `customer_information:customers:read` and
`customer_information:subscriptions:read`: RevenueCat documents the customer and aliases
endpoints under the first permission and the subscriptions and subscription-entitlements lists
under the second. This refines the PLAN §2 configuration note that names only the customer
permission.

The client constructors are `rcv2.NewSharedBudgetClient` (API and worker: every read spends
the D8 budget in `rate_limit_buckets`; `cc_app`, `cc_worker` and `cc_webhook` may each take
from their own shares, migration `20261220000300`, and must share one rate-limit secret) and
`rcv2.NewDevClient` (dev only, to reach `cmd/rcfake`). `NewClient` refuses a nil budget.

## 4. Errors (`problem+json`)

Every error uses the shared `ErrorResponse`; all responses carry `Cache-Control: no-store`.

| Situation | HTTP | Error code | Notes |
|---|---:|---|---|
| Flag OFF or user/resource not available | 404 | `not_found` | Flag gate runs before auth and input handling |
| Missing/invalid user bearer | 401 | `unauthorized` | Sync and status only |
| Missing/invalid webhook bearer or HMAC | 401 | `unauthorized` | Same response for every authentication failure |
| Invalid sync body or idempotency key | 400 | `validation_failed` | Sync accepts no body; key is required, 1–128 characters |
| Invalid webhook JSON/schema | 400 | `validation_failed` | Unknown RC fields remain accepted |
| Webhook body exceeds 64 KiB | 413 | `payload_too_large` | Rejected before JSON decode |
| Per-user or shared sync/read budget exhausted | 429 | `rate_limited` | Includes required `Retry-After` |
| Webhook edge budget exhausted | 429 | `rate_limited` | Includes required `Retry-After` |
| Unexpected database or server failure | 500 | `internal_error` | Fixed public message |
| RC unavailable or breaker open during sync | 503 | `upstream_unavailable` | Client keeps its last successful status |
| Database unavailable while accepting a webhook | 503 | `upstream_unavailable` | RevenueCat retries delivery |

## 5. Storage, access and privacy

- `subscriptions` is user-scoped, with ENABLE + FORCE RLS and one row per app user. The
  `cc_app` pool reads its own row; only `cc_webhook` can write the RC mirror and `pro`.
- `revenuecat_events` is service-only and has a unique `event_id`, allowlisted projection,
  body digest and processing state. `cc_app` and `cc_worker` cannot read or write it directly.
- `entitlements` retains the existing RLS and append-only audit trigger. A unique partial
  index on the RC subscription id prevents the same purchase backing multiple `pro` users.
- API and worker use different service accounts and a dedicated `cc_webhook` pool. Secret
  Manager grants one accessor binding per secret and consuming service account. Worker has no
  access to either webhook secret.
- Logs carry event metadata, outcome and keyed user hashes only. Raw payload, secrets, auth
  headers, store transaction identifiers and user PII are never logged.

## 6. Flag behavior

- `module_subscriptions` defaults OFF and has no prerequisites. OFF returns `404` for all
  three operations before authentication and input checks.
- OFF does not disable the trial or existing `pro` and `comp` access policy. Existing `pro`
  remains usable until its recorded end; no subscription data is deleted.
- When enabled, the client can show purchase and restore flows, but server access still comes
  only from the backend's RC synchronization.

## 7. Acceptance criteria

- Given a purchase or restore, when the app posts sync, then `getMe` and `getSubscription`
  reflect RC state and `pro` is available within the sync budget.
- Given a refund or expiry, when RC has no active entitlement, then `pro` is removed while
  existing data remains readable; the daily sweep catches a missed webhook within 24 hours.
- Given a duplicate, concurrent or out-of-order webhook, then one inbox row exists and the
  stored state reflects the newest RC read.
- Given a forged, unsigned or stale-signature webhook, then it answers `401` and writes no row.
- Given an RC alias merge that resolves to two app users, then neither has `pro`, outcome is
  `conflict_multi_user`, and a security alert is emitted.
- Given `module_subscriptions` OFF, then its three routes return `404`, trial behavior is
  unchanged, and existing `pro` and `comp` entitlements continue to work.
- Given RC is unavailable, then current access remains until `expires_at`, sync returns `503`,
  and accepted webhook events are retried.
- The Planes screen shows store-provided title, period and price, platform auto-renew terms,
  links to Terms and Privacy Notice, and Restore Purchases before a purchase can complete.

## 8. Contract and implementation status

Contract 0.22.0 reshapes the three pre-release placeholder operations and freezes them with
their schemas. `getSubscription`, `syncSubscription` and `receiveRevenueCatWebhook` are gated
by `module_subscriptions`; the webhook uses the dedicated `revenueCatWebhookSecret` scheme,
not user auth.

| Area | State (2026-12-19) |
|---|---|
| Data, roles, pools (M7-1) | Built: `subscriptions`, `revenuecat_events`, `entitlement_audit`, `deployment_marker`, `cc_webhook`, `cc_comp_admin`, `cc_audit_definer`, definers |
| Domain, REST v2 client, shared budget, fake (M7-2) | Built; the client has never spoken to real RevenueCat |
| Webhook, sync, reconcile worker, daily sweep (M7-3) | Built |
| `getSubscription`, `syncSubscription`, `cmd/comp`, alerts, deletion purge (M7-4.1–4.3, 4.5, 4.6) | Built. **M7-4.4** (delete the RC customer with the account) deferred: needs O1's `read_write` key |
| Mobile Planes, purchase flow, entry points (M7-5.1–5.4) | Built behind `PurchasesGateway` with a fake. **M7-5.5** (`purchases_flutter`) blocked on O6 |
| Fake-backed E2E and load (M7-7.1, M7-7.2) | Done: PLAN §8.1 |
| Store, RevenueCat, legal setup (M7-6), device matrix (M7-7.3) | **Owner-gated** (O1–O8) |
| Tech-lead and security gates (M7-7.5, M7-7.6) | Pending |

### 8.1 What the load test changed in this spec

- A snapshot is three requests (§3.4), so every capacity figure expressed in "reads" is a third
  of the request figure: about **32 syncs a minute** in total (sync share, 96 rpm), about **72
  webhook pulls a minute** (reserved share, 216 rpm) and **57,600 sweep reads a day** (120 rpm).
- A webhook burst beyond the reserved share is not an error: the event is stored
  `failed_upstream`, the answer stays `200`, and the worker applies it per user at the share's
  pace (§3.2), 100 stored events per 5-minute run (a worker batch limit found by the run, PLAN
  §8.1 follow-up). The webhook's `p95` budget therefore measures acceptance; inline processing is
  measured separately (PLAN §8.1).
