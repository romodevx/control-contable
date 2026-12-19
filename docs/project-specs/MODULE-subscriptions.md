# MODULE-subscriptions — M7 Subscriptions (`module_subscriptions`)

Status: **Spec (stage 1)** · Owner: PM · Date: 2026-12-19 · MoSCoW: **Must** · Depends on: M1, P0 access policy ·
Sources: [PLAN-subscriptions.md](PLAN-subscriptions.md) §§1–4, 8, 10 ·
[PRD.md](PRD.md) §§2, 7–8 · [ADR-0019](../adr/0019-subscriptions-revenuecat.md) ·
[threat-model-M7-subscriptions.md](../security/threat-model-M7-subscriptions.md)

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
- Only accepted `SANDBOX` / `PRODUCTION` environments can grant. In production, sandbox access
  is capped at 24 hours from the RC read and sandbox users outside the keyed-hash allowlist
  generate a security alert. The RC base URL is fixed in code; no base-URL setting is accepted.
- If RC's customer id and aliases resolve to multiple existing app users, no user receives
  `pro`; existing `pro` rows backed by those subscriptions are revoked and the security outcome
  is `conflict_multi_user`. A unique partial index independently enforces one RC subscription
  id per `pro` entitlement. `TRANSFER` revokes source users before granting destination users.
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
`product_id=weekly|monthly|yearly` pairs. The sandbox allowlist contains keyed user-id hashes.

### 3.4 RevenueCat REST v2 field mapping (checked 2026-12-19)

The adapter reads `GET /projects/{project_id}/customers/{customer_id}` followed by the
paginated `GET /projects/{project_id}/customers/{customer_id}/subscriptions` response. It maps
the subscription `id`, `product_id`, `ends_at`, `gives_access`, `status`,
`auto_renewal_status`, `environment`, `store`, `management_url`, and active
`entitlements.items[].id` fields into the internal snapshot. `ends_at` is milliseconds since
epoch and nullable; null never grants access. The provider has no standalone
`grace_period_expiration_at` field on this response, so `ends_at` is the finite access end for
an `in_grace_period` status. `in_grace_period` maps to `grace_period`; `in_billing_retry` maps
to `billing_retry`; `trialing` maps to `active`. `pending_changes.product.id` is recorded as
the pending product id; the current `product_id` remains authoritative until the change applies.
Only `app_store` and `play_store` are mapped to supported app stores; unknown stores cannot
produce a client-visible valid plan.

The project API key must grant both `customer_information:customers:read` and
`customer_information:subscriptions:read`: RevenueCat documents the customer endpoint under
the first permission and the subscriptions list under the second. This refines the PLAN §2
configuration note that names only the customer permission. The subscription list uses the
provider's `next_page` URL; pagination is followed only on the fixed RevenueCat origin and is
bounded to ten pages.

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
not user auth. Backend handlers and storage are later M7 stories.
