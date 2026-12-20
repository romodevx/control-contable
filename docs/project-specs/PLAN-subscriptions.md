# PLAN — Epic M7: subscriptions through RevenueCat

Status (2026-12-19): **built and tested against fakes through M7-5.4, M7-7.1, M7-7.2 and
M7-7.4**; the rest is owner-gated or a gate review ([§13](#13-status-2026-12-19)). The plan was
amended after the security BLOCK on PR #325 (R1–R5 and S1–S7 of
`.claude/reviews/M7-plan-security.md` applied here, in ADR-0019 and in the threat model).
Epic branch: `epic/M7-subscriptions` from `dev`. One `story/M7-n-*` per story; subtask PRs get
the light review, and those touching money, authn, RLS, migrations or crypto also get
@code-reviewer. Full gates (qa-sr, code-reviewer, tech-lead, **security at ASVS L3**) on the
epic PR to `dev`.
Decision record: [ADR-0019](../adr/0019-subscriptions-revenuecat.md). Threat model:
[threat-model-M7-subscriptions.md](../security/threat-model-M7-subscriptions.md).
This plan **replaces** rows M7-01..M7-15 of [PLAN-control-contable.md](PLAN-control-contable.md)
§M7 (mapping in §11); REL-05 and REL-07 keep depending on it.

## 1. Problem, scope, metrics

**Problem.** The app has a 7-day / 5 + 5 trial and a read-only mode (PRD §7), and the access
policy already honours a `pro` entitlement, but nobody can buy one. There is no paywall screen,
no store products, no RevenueCat (RC) wiring, and the draft M7 operations in the contract were
never frozen or built. The owner chose a full launch with store billing (2026-12-18).

**What we will and won't promise.** Prices and products live in the stores and RC; the app never
hardcodes a price. Access follows RC: a refund or a lapse puts the user back to read-only, and
their data is never deleted (PRD §7). We never cancel or refund anything ourselves: the store does.

**MoSCoW**

- **Must**
  - Backend, **no new third-party dependency**: RC REST API v2 through `net/http`.
  - Webhook `POST /v1/webhooks/revenuecat`: bearer secret **and** HMAC signature in every
    environment but `dev` (no bearer-only mode), idempotent by `event.id`, out-of-order safe
    (RC read outside the transaction, `rc_state_at` = request-sent instant, event timestamps),
    an allowlisted projection of the payload plus the body's SHA-256 stored in an inbox (no raw
    body), dedicated `cc_webhook` DB role and pool.
  - One RC subscription backs at most one of our users: unique index on the subscription id
    for `pro` rows, alias-merge rule (more than one of our users on one RC customer → grant
    none, alert), transfers revoke before they grant.
  - Post-purchase sync `POST /v1/subscription/sync` and `GET /v1/subscription`.
  - `pro` entitlement writes from RC reads only; refund, cancellation, billing grace, billing
    retry, expiry, product change and transfer all handled by "poke and pull" (ADR-0019 D2).
  - Access-policy integration: trial → `pro` on purchase; read-only after expiry or refund;
    `comp` for demos and QA through an operator CLI with a typed production confirmation,
    operator taken from the authenticated database login, and an append-only audit row in the
    same transaction.
  - Sandbox vs production handling (ADR-0019 D7) and a fake RC for tests and `dev`.
  - Reconcile worker job (backlog retries, near-expiry re-reads, re-enable sweep, and a
    **daily re-read of every active `pro` user** within ≤ 25 % of RC's rate limit) and a
    90-day inbox purge; account deletion purges the user's inbox rows.
  - One Postgres token bucket for every RC read with reserved shares; RC `429` / `404` never
    open the circuit breaker.
  - RC base URL fixed in code; the fake and `cmd/rcfake` refused outside `dev` and absent from
    production images; one Secret Manager binding per secret and service account, API and
    worker on different service accounts.
  - Mobile: Cobalto **Planes** screen from RC offerings, purchase, **Restaurar compras**,
    **Administrar suscripción**, store-required legal copy with links to Términos and Aviso de
    privacidad, all behind a `PurchasesGateway` port with a fake until the owner approves
    `purchases_flutter`.
  - Contract 0.22.0 (§3), flag ON/OFF contract tests, RLS isolation tests, L3 security gate.
- **Should**
  - Account deletion also deletes the RC customer (M7-4.4; needs a `read_write` v2 key).
  - Billing-issue banner on Inicio ("Actualiza tu método de pago en la tienda").
  - Registro subtitle "Prueba gratis 7 días. Sin tarjeta." (RD-10 follow-up, owner product copy).
- **Could**
  - Transfer-abuse alert dashboard (the alert itself is Must, T5).
- **Won't (this epic)**
  - Store intro offers or store free trials (PRD §7), promo codes, web checkout (NG4), family
    sharing, upgrades UI beyond what the store sheet does, per-taxpayer pricing.

**Metrics** (from M7-4.5 metrics, reviewed 30 days after launch)

- Purchase → `pro` visible in the app: p95 ≤ 5 s (sync path), p99 ≤ 60 s (webhook path).
- Webhook: p95 ≤ 1.5 s, 0 % 5xx outside DB outages; inbox backlog older than 15 min: 0.
- Refund → read-only within 2 h of RC's `CANCELLATION` (bounded by RC delivery).
- Zero `pro` rows without a matching RC active entitlement: the daily sweep's
  `subscriptions_sweep_mismatch_total{reason="pro_revoked"}` stays at 0 (every increment is a
  lost revocation and alerts); sweep lag (oldest active `pro` not re-read) ≤ 24 h.
- `conflict_multi_user` outcomes: 0 expected; each one is a support ticket and a security event.

### Acceptance criteria (Given / When / Then)

- **M7-AC1.** Given a trial or read-only user, when they buy any plan in the store sheet, then
  the app calls sync, `GET /v1/me` answers `access: pro`, and creates no longer answer `402`.
- **M7-AC2.** Given a `pro` user, when RC reports a refund, expiry or billing retry, then the
  `pro` row is removed and the next create answers `402 entitlement_required`; reads, deletes
  and restores still work.
- **M7-AC3.** Given a user in store billing grace, then `access` stays `pro` until RC's
  entitlement expiry and the plan shows `state: grace_period`.
- **M7-AC4.** Given the same event delivered twice, concurrently, or after a newer one, then
  exactly one inbox row exists and the stored state equals RC's latest read.
- **M7-AC5.** Given a forged, replayed-with-stale-timestamp or unsigned webhook, then `401`, and
  no row is written.
- **M7-AC5b.** Given one RC customer whose id and aliases match two of our users, then neither
  holds `pro`, the outcome is `conflict_multi_user` and an alert fires. Given a `TRANSFER`,
  the source loses `pro` before the destination gains it, and no two users ever hold the same
  RC subscription.
- **M7-AC5c.** Given a refund whose webhook never arrives, then the daily sweep removes `pro`
  within 24 h.
- **M7-AC6.** Given RC is down, then existing `pro` users keep access until `ends_at`, the
  webhook answers `200` and the event is retried by the worker, and sync answers `503`.
- **M7-AC7.** Given `module_subscriptions` OFF, then the three operations answer `404`, the app
  shows no "Ver planes", trial rules still apply, existing `pro` rows keep working, and `comp`
  grants still work.
- **M7-AC8.** The Planes screen shows, before purchase, each plan's title, length and store
  price, the auto-renew terms for the platform, links to Términos and Aviso de privacidad, and
  Restaurar compras (App Store 3.1.2, Google Play subscriptions policy).

## 2. Design summary

The decisions are in ADR-0019 (D1–D12). In one picture:

```
App ─▶ store sheet (purchases_flutter, appUserID = user UUID) ─▶ Store ─▶ RevenueCat
 │                                                                     │ webhook (Bearer + HMAC)
 │ POST /v1/subscription/sync (JWT, Idempotency-Key)                    ▼
 └──────────────────────────────▶ subscriptions.Sync(userID) ◀── webhook inbox (revenuecat_events)
                                        │  1. sent_at := now(); RC v2 GET   ▲
                                        │     customer (+subs), NO tx held  └── worker subscriptions_reconcile
                                        │     (shared RC token bucket)         (ids via cc_worker; daily sweep)
                                        ▼
                         2. short tx: advisory lock per user
                            UPSERT subscriptions WHERE excluded.rc_state_at (= sent_at) newer
                            INSERT/UPDATE/DELETE entitlements(kind='pro')   (cc_webhook pool, SET LOCAL user)
                            unique (subscription id) WHERE kind='pro'; audit row by trigger
                                        │
access.Policy / access.Summary.View ◀───┘ (unchanged; cc_app, in the caller's transaction)
```

- **New module `internal/subscriptions`** (hexagonal):
  - `domain`: `Snapshot` (an RC read), `Mapping` (snapshot → plan state and `pro` decision),
    `UserSet` resolution (UUID filter, aliases, transfers, revoke-before-grant order), the
    multi-user rule, `EventOutcome` (`processed`, `superseded`, `skipped_test`,
    `skipped_environment`, `skipped_anonymous`, `skipped_unknown_user`, `conflict_multi_user`,
    `failed_upstream`), the superseded rule (ADR-0019 D3). Pure, table-tested.
  - `usecase`: `SyncUser` (the one write path), `IngestEvent`, `ReconcileBatch`, `GetStatus`.
  - ports: `CustomerSource` (RC), `SubscriptionStore`, `EventInbox`, `EntitlementWriter`,
    `UnitOfWork` (cc_webhook).
  - `infra`: `rcv2` (REST v2 client, base URL constant, breaker, shared token bucket),
    `rcfake` (fake, dev and tests only), `store` (GORM/SQL on both pools), `webhookauth`
    (bearer + HMAC, strict header parser).
  - `adapter/http`: handlers for the three operations; the webhook authenticator is registered
    under `revenueCatWebhookSecret` in `cmd/api` (ADR-0011 §2).
- **Existing code touched:** `cmd/api` (second pool, authenticator, limits, not-built list),
  `cmd/worker` (two jobs, second pool), `cmd/comp` (new), `internal/auth` account deletion
  (calls the inbox purge and audit-redaction definers in its transaction),
  `internal/platform/config` (RC config), Terraform `modules/app/secrets.tf` (per-secret
  bindings, separate worker service account) + `monitoring.tf`. `internal/platform/access` is **not**
  changed (ADR-0011 §1: M7 writes `pro`, the policy only reads).
- **Flag:** `module_subscriptions` (already registered, in `demo_monetization`; no
  prerequisites). Starts OFF everywhere; ON in staging after M7-7.1, in production after the
  security gate and the owner items.
- **Configuration** (12-factor, validated at boot, fail-closed outside `dev`):

| Variable | Kind | Consumers | Notes |
|---|---|---|---|
| `SUBSCRIPTIONS_DATABASE_URL` | secret `api-webhook-database-url` | api, worker | `cc_webhook` login |
| `REVENUECAT_API_KEY` | secret `revenuecat-api-key` | api, worker | v2 secret key, `customer_information:customers:read` + `customer_information:subscriptions:read` |
| `REVENUECAT_WEBHOOK_AUTH` (+ `_PREVIOUS` during rotation) | secret `revenuecat-webhook-auth` | api | Bearer value configured in RC |
| `REVENUECAT_WEBHOOK_SIGNING_SECRET` | secret `revenuecat-webhook-signing-secret` | api | HMAC secret |
| `REVENUECAT_PROJECT_ID` | env | api, worker | Not secret |
| `REVENUECAT_ACCEPTED_ENVIRONMENTS` | env | api, worker | staging `SANDBOX`; production `PRODUCTION,SANDBOX` |
| `REVENUECAT_PRODUCT_PERIODS` | env | api, worker | `cc_pro_weekly=weekly,cc_pro_monthly=monthly,cc_pro_yearly=yearly` |
| `REVENUECAT_ENTITLEMENT_ID` | env | api, worker | `pro`: the RC entitlement **lookup_key**, not the opaque `entl…` id (M7-2 review) |
| `REVENUECAT_MODE` | env | api, worker | `live` (default) or `fake` (`APP_ENV=dev` only). There is **no base-URL variable**: `live` always calls `https://api.revenuecat.com/v2` (constant) |
| `REVENUECAT_SANDBOX_ALLOWED_USERS` | env | api, worker | Keyed hashes of reviewer / tester user ids. In production a sandbox subscription grants `pro` (24 h cap) only to users on it; a production sandbox row outside it grants nothing and raises a security alert (ADR-0019 D7, amended in M7-2) |

  Secrets are declared in Terraform, **never valued by it**, and gated by a
  `subscriptions_enabled` variable (the `anthropic-api-key` pattern), so Cloud Run never gets
  a revision that references an empty secret. **Each secret gets its own accessor binding per
  consuming service account**; no SA has the project-level accessor role; the API and the
  worker run as different SAs, and the worker has no binding on the two webhook secrets
  (Terraform test).
- **RC budget** (ADR-0019 D8): one Postgres token bucket `revenuecat_v2`, self-cap 432 rpm;
  webhook + backlog / near-expiry ≥ 216 rpm reserved, app sync ≤ 96 rpm total, daily sweep
  ≤ 120 rpm (25 % of 480). The breaker counts only transport errors, timeouts and `5xx`.

- **Latency budgets:** `getSubscription` p95 ≤ 100 ms, p99 ≤ 250 ms; `syncSubscription`
  p95 ≤ 1.5 s, p99 ≤ 4 s (one RC round trip); webhook p95 ≤ 1.5 s, p99 ≤ 4 s.
- **Complexity:** each sync is O(s) in the user's RC subscriptions (s ≤ 3 in practice, pages
  bounded at 10) plus O(1) indexed writes; the reconcile sweep is O(k log k) over k candidate
  rows through the `(state, expires_at)` partial index; the daily sweep is O(a) RC reads per
  day for a active `pro` users, paced at `ceil(a / 288)` per 5-minute run, O(log a) per keyset
  step on `user_id`; the inbox insert is O(log n) on the PK.

## 3. Contract changes (design for 0.22.0; written into `openapi.yaml` by M7-0.2)

The three M7 operations were drafted in 0.1.0 and never frozen, and nothing was built on them,
so they are reshaped in place (pre-release, CONTRACT.md "never frozen" rule) and **frozen at
0.22.0**. Everything else is additive. Frozen nodes reused unchanged: `AccessSummary`,
`AccessLevel`, `ErrorResponse`, `TooManyRequests`, `Unauthorized`, `NoStore`. No `ErrorCode` is
added (`upstream_unavailable`, `payload_too_large`, `rate_limited`, `validation_failed` exist).
`getMe` is not touched: it already carries `access` whatever the flag says.

| Operation | Change |
|---|---|
| `GET /v1/subscription` (`getSubscription`, `module_subscriptions`, `bearerAuth`) | `200 SubscriptionStatus` (reshaped below). Adds `429` (budget `subscription_reads`, 600/h per user). `401`, `404`, `500` as today. `access` is produced by `accesshttp.Summary` (ADR-0011 §3) |
| `POST /v1/subscription/sync` (`syncSubscription`, `module_subscriptions`, `bearerAuth`) | **Required `Idempotency-Key`** header (1–128 chars). No request body (any body → `400 validation_failed`). The same key as the caller's last sync within 24 h returns the stored status **without** calling RC (a client retry of a timed-out sync); a new key pulls RC. Never `409` (the operation converges to RC state, so a replay cannot diverge). `200 SubscriptionStatus`; `400`, `401`, `404`, `429` (budget `subscription_syncs`, 30/h per user, **or** the global sync share of the RC bucket is spent; both send `Retry-After`), `500`, `503 upstream_unavailable` (RC unreachable or breaker open; the client keeps the last `getSubscription`) |
| `POST /v1/webhooks/revenuecat` (`receiveRevenueCatWebhook`, `module_subscriptions`, `security: [revenueCatWebhookSecret]`, not `x-public`) | Adds required header parameter `X-RevenueCat-Webhook-Signature` (`t=<unix>,v1=<hex>`, max 256 chars). Body limit 64 KiB (`OperationBodyLimits`). Responses: `200` (no body; stored, processed, superseded, skipped or duplicate), `400`, `401`, `404`, `413 payload_too_large`, `429` (per-client edge limit 300/min), `500`, `503` (database only, ADR-0019 D6). Description states that the body is a signal and never trusted for state |

**Schemas (0.22.0)**

```yaml
SubscriptionStatus:            # reshaped (was {access, plan?}); frozen at 0.22.0
  type: object
  required: [access, plan, synced_at]
  properties:
    access: { $ref: '#/components/schemas/AccessSummary' }     # frozen, reused
    plan:
      oneOf: [ { $ref: '#/components/schemas/SubscriptionPlan' }, { type: 'null' } ]
    synced_at:
      type: [string, 'null']
      format: date-time
      description: Instant of the RevenueCat read this status reflects; null before any read.

SubscriptionPlan:              # reshaped; enums are named components (ADR-0003)
  type: object
  required: [product_id, period, store, state, expires_at, will_renew, management_url, sandbox]
  properties:
    product_id: { type: string, maxLength: 100 }
    period: { oneOf: [ { $ref: '#/components/schemas/SubscriptionPeriod' }, { type: 'null' } ] }
    store: { $ref: '#/components/schemas/SubscriptionStore' }
    state: { $ref: '#/components/schemas/SubscriptionState' }
    expires_at: { type: string, format: date-time }   # access ends (includes store grace)
    will_renew: { type: boolean }
    management_url: { type: [string, 'null'], format: uri, maxLength: 2048 }
    sandbox: { type: boolean }                         # QA / App Review only

SubscriptionPeriod: { type: string, enum: [weekly, monthly, yearly] }
SubscriptionStore:  { type: string, enum: [app_store, play_store] }
SubscriptionState:
  type: string
  enum: [active, grace_period, billing_retry, paused, expired]
  description: >-
    active and grace_period give pro until expires_at; billing_retry, paused and expired
    do not (the plan is still shown so the app can explain why access ended).
    Append-only, like ErrorCode: clients map unknown values to "expired".

RevenueCatWebhook:             # extended subset; unknown fields accepted and stored raw
  required: [api_version, event]
  event (additionalProperties: true):
    required: [id, type, app_user_id, event_timestamp_ms]
    id: string (1-128)
    type: string (1-64, open: no enum, so new RC types never 400)
    app_user_id, original_app_user_id: string (1-200)
    aliases, transferred_from, transferred_to: [array, 'null'] of string (≤ 50 items)
    environment: SANDBOX | PRODUCTION
    event_timestamp_ms: int64
    expiration_at_ms, purchased_at_ms, grace_period_expiration_at_ms: [int64, 'null']
    product_id, store, period_type, cancel_reason, expiration_reason: string (open)
    entitlement_ids: [array, 'null'] of string
```

- **Examples** use the existing placeholder user id, product `cc_pro_monthly`, and no realistic
  secret, token or signature value (`t=1791907200,v1=<hex>` is written as a described
  placeholder, never a plausible digest; GitGuardian scans every commit).
- **Security scheme** `revenueCatWebhookSecret` keeps its name and type; its description gains
  "the HMAC header is checked by the same authenticator".
- **Lint and tooling:** Redocly lint, frozen-hash rule, flagmap regeneration (`cmd/flagmapgen`),
  `make mobile-client` (Dart client) and the mobile kind guard; CONTRACT.md gets the 0.22.0 row.
- **Contract tests** (`backend/cmd/api/subscriptions_contract_integration_test.go`): every
  operation and status above, flag ON and OFF (including the webhook's `404` before
  authentication), the identical-`401` rule, `Retry-After` on `429`, and `no-store` on every
  response.

## 4. Data and migrations

All expand-only; local migrations run freely, shared databases need owner approval.

**`subscriptions`** (user-scoped; ENABLE + FORCE RLS from the first migration)

| Column | Type | Notes |
|---|---|---|
| `user_id` | uuid PK, FK `users` ON DELETE CASCADE | One mirror row per user RC was asked about |
| `state` | text NOT NULL | `CHECK IN ('none','active','grace_period','billing_retry','paused','expired')` |
| `product_id` | text | NULL when `state = 'none'` (CHECK) |
| `period` | text | `CHECK IN ('weekly','monthly','yearly')` or NULL (unknown product) |
| `store` | text | `CHECK IN ('app_store','play_store')` or NULL when `none` |
| `environment` | text | `CHECK IN ('production','sandbox')` or NULL when `none` |
| `rc_subscription_id` | text | RC's stable subscription id |
| `expires_at` | timestamptz | NULL only when `none` (CHECK) |
| `will_renew` | boolean NOT NULL DEFAULT false | |
| `management_url` | text | `CHECK (length ≤ 2048)` |
| `rc_state_at` | timestamptz NOT NULL | Monotonic guard (ADR-0019 D3) |
| `last_sync_key_hash` | bytea | SHA-256 of the last sync's `Idempotency-Key` |
| `last_full_read_at` | timestamptz | Last RC read of any kind; drives the sweep's lag metric and `reenable` |
| `last_attempt_at` | timestamptz | The later of the last stored full read and the last failed reconcile read; every candidate list orders by it (migration 0600, security review M7-3 N1) |
| `read_failures` | integer NOT NULL DEFAULT 0 | Consecutive failed reconcile reads, `CHECK (≥ 0)`, reset by the next stored read (0600) |
| `last_synced_at` | timestamptz | |
| `created_at`, `updated_at` | timestamptz | `set_updated_at` trigger |

- Policies: `cc_app` SELECT own; `cc_webhook` SELECT / INSERT / UPDATE / DELETE own (all on
  `(SELECT app_user_id())`). Column-level grants; no grant to `cc_worker`.
- Partial index `subscriptions_reconcile_idx (expires_at) WHERE state IN ('active','grace_period','billing_retry')`
  for the near-expiry list, and `subscriptions_attempt_holder_idx (last_attempt_at NULLS FIRST,
  user_id) WHERE state IN ('active','grace_period')` for the sweep's stalest-attempt order
  (migration 1200; ADR-0019 D2 d). EXPLAIN (ANALYZE, BUFFERS)
  (`TestSubscriptions_ExplainUsesPartialIndexes`, 20 000 users, 5 % active, PostgreSQL 18):
  near-expiry → `Index Scan using subscriptions_reconcile_idx` (0.07 ms); sweep →
  `Index Only Scan using subscriptions_attempt_holder_idx` hash-joined with
  `entitlements_pro_subscription_key` (0.23 ms, 0 heap fetches). No sequential scan.
- Superseded and dropped by the contract migration 1300 (M7 epic gate M1; the module had never
  shipped): `subscriptions_daily_sweep_idx (user_id)` (the first design's `user_id` cursor),
  `subscriptions_stalest_active_idx` (0500) and `subscriptions_attempt_active_idx` (0600).

**`revenuecat_events`** (service-only inbox, no RLS, no user read path; **no raw body**)

| Column | Notes |
|---|---|
| `event_id` text PK | `CHECK (length 1–128)` |
| `type`, `environment` | text NOT NULL |
| `app_user_id` | text NOT NULL (as sent; may be anonymous or foreign) |
| `user_ids` | uuid[] NOT NULL DEFAULT '{}' (existing users the event resolved to; deletion key) |
| `event_at` | timestamptz NOT NULL (`event_timestamp_ms`) |
| `projection` | jsonb NOT NULL: the allowlisted fields only (ADR-0019 D4); `CHECK (pg_column_size ≤ 16384)` |
| `body_sha256` | bytea NOT NULL, `CHECK (length = 32)`: hash of the HMAC-verified raw bytes |
| `received_at`, `processed_at`, `next_attempt_at` | timestamptz |
| `attempts` | smallint NOT NULL DEFAULT 0 |
| `outcome` | text, `CHECK IN (…EventOutcome…)` |

- The projection is built by an explicit allowlist in Go (`subscriptions/infra/store`), never
  by deleting keys from the raw map; a test feeds a payload with every dropped field
  (`subscriber_attributes`, `presented_offering_context`, `country_code`, `currency`, `price*`,
  `takehome_percentage`, `tax_percentage`, `commission_percentage`, `transaction_id`,
  `original_transaction_id`, unknown keys) and asserts none is persisted.
- ENABLE + FORCE RLS with role-gated policies (`cc_webhook` SELECT / INSERT / UPDATE;
  `cc_worker_definer` SELECT / DELETE for the purges), so the P0-28 sweep holds.
- Partial index `(next_attempt_at) WHERE processed_at IS NULL` for the backlog; GIN indexes on
  `user_ids` and on `revenuecat_event_identities(app_user_id, projection)` (every identity a
  row names, lower-cased; migration 0900) for the deletion purge.
- Grants: `cc_webhook` INSERT, SELECT, UPDATE (`user_ids`, `processed_at`, `next_attempt_at`,
  `attempts`, `outcome`). `REVOKE ALL … FROM PUBLIC, cc_app, cc_worker`.
- Purges (SECURITY DEFINER, owned by `cc_worker_definer`): `purge_revenuecat_events(days)`
  (worker, 90 days); `purge_revenuecat_events_for_user(user_id uuid, user_hash text)` (EXECUTE
  to `cc_app`, called by `deleteMe` in its transaction after the `users` row is gone; migration
  0800 replaced the one-argument version, security review M7-1 F2): a row naming only the user
  is deleted; a row that also names another user keeps its evidence until the 90-day purge,
  with every spelling of the leaver's id replaced by the keyed user hash (32 lower-case hex,
  computed by the caller).

**`deployment_marker`** (migration 1100): one row (`singleton boolean PK`, `environment` ∈
`local`, `dev`, `staging`, `production`, `set_at`), ENABLE + FORCE RLS. `cc_owner` writes it
after migrations in each shared database; `cc_comp_admin` reads it. The comp CLI takes its
environment from this row, never `APP_ENV` (security review M7-4 R1, R3).

**`entitlements`** (existing):
- `CREATE UNIQUE INDEX CONCURRENTLY entitlements_pro_subscription_key ON entitlements
  (rc_original_transaction_id) WHERE kind = 'pro'` (separate non-transactional migration; the
  table has no `pro` rows yet, so it cannot fail on existing data). `COMMENT ON COLUMN
  rc_original_transaction_id` records that it holds RC's subscription id (ADR-0019 D2).
- New NOLOGIN role `cc_comp_admin` with a policy `FOR ALL … USING/WITH CHECK (user_id =
  (SELECT app_user_id()) AND kind = 'comp')`, column grants for comp writes, SELECT on
  `entitlement_audit`. Operators' IAM database users (shared environments) or local logins are
  granted `cc_comp_admin` with `SET` only. The `cc_owner` comp policy stays for migrations
  but the CLI no longer uses it.
- The first draft's `comp_reason` column is **dropped from the design** (the reason lives
  only in the audit table).

**`entitlement_audit`** (append-only, no RLS read path for users)

| Column | Notes |
|---|---|
| `id` | uuid PK DEFAULT uuidv7() |
| `at` | timestamptz NOT NULL DEFAULT now() |
| `action` | `CHECK IN ('granted','updated','revoked')` |
| `kind` | `CHECK IN ('pro','comp')` |
| `user_id` | uuid NOT NULL, **no FK** (survives account deletion) |
| `until` | timestamptz (new `ends_at`; NULL = open-ended comp or revocation) |
| `operator` | text NOT NULL = `session_user` |
| `source` | `CHECK IN ('comp_cli','revenuecat','account_deletion')`, from `SET LOCAL app.audit_source` (default `account_deletion` on DELETE without a source) |
| `reason` | text, required (3–200 chars) for `comp_cli` writes, from `SET LOCAL app.audit_reason` |

- Written only by `entitlements_audit` (AFTER INSERT OR UPDATE OR DELETE FOR EACH ROW WHEN kind
  IN ('pro','comp')), a SECURITY DEFINER trigger function owned by NOLOGIN `cc_audit_definer`
  (the only role with INSERT). No role has UPDATE or DELETE except two definer functions:
  `redact_entitlement_audit_for_user(uuid)` (sets `reason = 'redacted'`, EXECUTE to `cc_app`,
  called by `deleteMe`) and `purge_entitlement_audit(days)` (worker, 2 years).
- ENABLE + FORCE RLS with role-gated policies: `cc_audit_definer` INSERT / SELECT / DELETE and
  an UPDATE policy limited to `user_id = app_user_id()` with `reason = 'redacted'` (C1 enforced
  in the database too); `cc_comp_admin` SELECT. `cc_owner` matches no row. A pro / comp change
  without a valid `app.audit_source` is refused (`23514`).
- Index `(user_id, at)` for support lookups.

**Definer function** `subscription_reconcile_candidates(p_mode text, p_horizon interval,
p_since timestamptz, p_limit int)` → `uuid[]` (migrations 0500, 0600, 1200; owned by NOLOGIN
`cc_worker_definer`, **EXECUTE to `cc_worker` only**), every list ordered by
`last_attempt_at NULLS FIRST, user_id`, limit 1–1000: `sweep` (`active` or `grace_period` rows
with a `pro` entitlement), `near_expiry` (access ending within `p_horizon` ≤ 24 h or ended in the
last 24 h while renewing, not attempted within the hour), `reenable` (non-`none` rows not fully
read since `p_since`). `subscription_sweep_stats()` (0400, 1200; `cc_worker`) returns the
holder count for pacing and the oldest `last_full_read_at` for the lag metric. Ids and counts
only. *(The first design, `subscription_reconcile_users(mode, horizon, after_user_id, limit)`
with a `user_id` keyset, was replaced at the M7-3 review and dropped by migration 1300.)*

**Tests** (testcontainers): RLS isolation on `subscriptions` (A cannot read, insert, update or
delete B's row, with FORCE lifted too); privilege matrix (`cc_app` cannot write `subscriptions`
or `pro`, cannot read `revenuecat_events` or `entitlement_audit`; `cc_webhook` cannot touch
`trial` / `comp` and cannot execute `subscription_reconcile_candidates`; `cc_comp_admin` cannot touch
`pro` / `trial`; no role can UPDATE / DELETE `entitlement_audit` directly); unique index (second
`pro` row with the same subscription id → `23505`); audit trigger (one row per grant, update,
revoke and cascade; rolled back with a failed write; comp without reason refused); CHECK
coverage; purge functions' scope (90-day, per-user, audit redaction).

## 5. Breakdown

Estimates in working days. "Codex" = suggested `codex-task impl` effort (high for money,
authn, RLS, concurrency, migrations).

| ID | Story / subtask | Owner | Depends on | Estimate | Codex | Blocked by |
|---|---|---|---|---|---|---|
| **M7-0** | **Spec, contract and config** | | | **2.5 d** | | |
| M7-0.1 | ADR-0019, threat model, this plan (PR #325, amended after the security BLOCK); then `MODULE-subscriptions.md` (domain rules, outcome table incl. `conflict_multi_user`, error matrix) and PRD §7 note on App Review / comp | architect, security, pm | — | 0.5 d | — | owner approval of this plan |
| M7-0.2 | Contract 0.22.0 (§3): reshape + freeze, lint, CONTRACT.md row, flagmap and Dart client regeneration | architect | 0.1 | 0.5 d | medium | — |
| M7-0.3 | Config loader for §2 variables (boot validation, HMAC secret required outside `dev`, fake only in `dev`, no base-URL variable, product-period map, sandbox allowlist) + Terraform: secret declarations gated by `subscriptions_enabled`, **one accessor binding per (secret, service account)**, separate worker service account, Terraform tests asserting no project-level accessor role and no worker binding on the webhook secrets (plan only, no apply) | backend-sr, devops-sr | 0.1 | 1.5 d | medium | — |
| **M7-1** | **Data** | | M7-0.1 | **2.5 d** | | |
| M7-1.1 | Migrations §4: `subscriptions`; `revenuecat_events` (projection + `body_sha256`, `user_ids`); `entitlements_pro_subscription_key` unique partial index (own non-transactional migration); `entitlement_audit` + definer trigger + redaction / purge definers; `cc_comp_admin` role and policy; `subscription_reconcile_users` (EXECUTE `cc_worker` only); inbox purge definers (90-day and per-user); the per-user purge and redaction definers act only on `current_setting('app.current_user_id')` and refuse any other id (security C1, with a cross-user test); RLS isolation, privilege, unique-index and audit-trigger tests; EXPLAIN ANALYZE on the partial indexes | db-sr | 0.1 | 2 d | high | — |
| M7-1.2 | `cc_webhook` login in local compose + `pgdb` second pool in API and worker + role guard on every pool at boot; local operator login with `cc_comp_admin` | backend-sr | 1.1 | 0.5 d | high | — |
| **M7-2** | **Domain, RC client, fake** | | M7-0.2 | **4.75 d** | | |
| M7-2.1 | Domain: snapshot → plan state and `pro` decision (refund, grace, billing retry, paused, expired, product change, two stores, null expiry, sandbox 24 h cap), user-set resolution with **revoke-before-grant ordering**, **multi-user rule** (`conflict_multi_user`), event outcomes, superseded rule; table tests ≥ 95 % coverage | backend-sr | 0.2 | 1.5 d | high | — |
| M7-2.2 | RC REST v2 client on `net/http`: **constant base URL**, get customer + subscriptions (bounded pagination), error mapping (`404` → state `none`), 3 s timeout, 2 attempts with full jitter and `Retry-After`, circuit breaker counting **only transport errors, timeouts and `5xx`** (never `429` / `404`; other `4xx` page), **shared Postgres token bucket** with reserved shares (ADR-0019 D8); RC docs / Context7 re-check first | backend-sr | 2.1 | 2 d | high | O1 for the live smoke only |
| M7-2.3 | `rcfake` (httptest v2 subset, scripted faults, alias-merge and transfer scenarios, signed-webhook emitter) + `cmd/rcfake` for compose (`dev` only: refuses to start unless `APP_ENV=dev`, control endpoint `POST /_fake/purchase`), excluded from the production `Dockerfile`, CI check that production images and the Terraform workload list hold only `api`, `worker`, `migrate` | backend-sr | 2.2 | 1.25 d | medium | — |
| **M7-3** | **Ingestion** | | M7-1, M7-2 | **5.25 d** | | |
| M7-3.1 | Webhook authenticator: raw-body capture within the 64 KiB limit, bearer (current + previous, constant time) **and** HMAC (±5 min) in every environment but `dev`, strict signature-header parser (one `t`, one or more `v1`, ≤ 256 chars, duplicates / unknown keys rejected), one `401`; registered under `revenueCatWebhookSecret` | backend-sr | 2.3, 1.2 | 1 d | high | — |
| M7-3.2 | `SyncUser` use case: record `sent_at`, **RC read outside any transaction**, then a short transaction (advisory lock, statement timeout 2 s, guarded upsert on `rc_state_at = sent_at`, `pro` write only if applied, audit source `revenuecat`); unique-index conflict → re-pull the current holder under its lock, retry once, never overwrite; environment filter; concurrency tests (50 parallel syncs and events; **slow older read answered last loses**; transfer events reversed and concurrent → never two holders) | backend-sr | 2.1, 1.2 | 1.5 d | high | — |
| M7-3.3 | Webhook handler + `IngestEvent`: validation, **allowlisted projection + `body_sha256`** (no raw body), inbox insert, outcomes, inline processing within 10 s, response matrix (ADR-0019 D6), contract tests, flag ON/OFF, log-capture and storage-minimization tests | backend-sr | 3.1, 3.2, 0.2 | 1.25 d | high | — |
| M7-3.4 | Worker jobs `subscriptions_reconcile` (ids via `cc_worker`, writes via cc_webhook; backlog backoff 1 min → 1 h, give up + alert at 48 h; near-expiry re-reads; re-enable sweep; **daily sweep of every active `pro` user**, `ceil(active / 288)` per run, ≤ 120 rpm bucket share, yields when spent, mismatch and lag metrics) and `revenuecat_events_purge` (90 days) + `entitlement_audit` purge (2 years) | backend-sr | 3.2 | 1.5 d | high | — |
| **M7-4** | **User API, operations, observability** | | M7-3.2 | **4.25 d** | | |
| M7-4.1 | `getSubscription` (cc_app read, `accesshttp.Summary`, plan mapping), budget, contract tests ON/OFF | backend-sr | 3.2, 0.2 | 0.5 d | medium | — |
| M7-4.2 | `syncSubscription` (Idempotency-Key replay, `503`, budget), contract tests | backend-sr | 4.1 | 0.5 d | high | — |
| M7-4.3 | `cmd/comp` grant / revoke / list: connects as the **operator's own login** (Cloud SQL IAM database user through the Auth Proxy in shared environments) and `SET ROLE cc_comp_admin`; operator = `session_user`; **dry run by default**, `-apply` to write; **typed `-confirm=<environment>`** for anything but `local` and `dev` on the compose stack, where the environment is the **database's `deployment_marker` row** (written by `cc_owner` per environment; never the operator's `APP_ENV`, review M7-4 R1, R3); `-forever` refused outside `local` and `dev` without a second typed `-confirm-forever=<user uuid>`; reason required via `SET LOCAL app.audit_reason` (audit row by trigger, same transaction); log line with the action and the audit row id only, **never the reason** or a user identifier | backend-sr | 1.1 | 1 d | high | — |
| M7-4.4 | (Should) Account deletion enqueues RC customer deletion (worker, outbox, `read_write` key) | backend-sr | 3.4 | 1 d | high | O1 (key scope) |
| M7-4.5 | Metrics and alerts: events by type/outcome, RC latency, breaker state and bucket usage per share, backlog age, sweep mismatch (`pro_revoked` alerts) and sweep lag, `subscription_alias_conflict`, sandbox active in production and sandbox outside the allowlist, transfers per store subscription, webhook auth failures; `monitoring.tf` alert policies | devops-sr | 3.3 | 0.75 d | medium | — |
| M7-4.6 | Account deletion (`deleteMe`): in its transaction, call `purge_revenuecat_events_for_user` and `redact_entitlement_audit_for_user`; the `pro` / `comp` cascade leaves `account_deletion` audit rows; integration test | backend-sr | 1.1, 3.3 | 0.5 d | high | — |
| **M7-5** | **Mobile (Flutter, Cobalto)** | | M7-0.2 | **6.25 d** | | |
| M7-5.1 | `PurchasesGateway` port (`configure`, `logIn`, `currentOffering`, `purchase`, `restore`), domain models (`PlanOffer`, `PurchaseOutcome`: success / cancelled / pending / failed), `FakePurchasesGateway` (in-memory, and a `dev` mode that drives `cmd/rcfake`), Riverpod wiring | frontend-sr | 0.2 | 1 d | medium | — |
| M7-5.2 | Planes screen per `docs/design/cobalto/Planes.dc.html`: packages from the current offering (2 or 3), yearly preselected, savings line computed from store prices (never "2 meses gratis" literal), perks copy, platform legal copy (§7), Términos / Aviso links from `listLegalDocuments`, Restaurar compras; loading, offline, empty-offering and pending states; a11y ×2 text, light/dark goldens | frontend-sr | 5.1 | 2 d | medium | — |
| M7-5.3 | Purchase and restore flow: store sheet → `syncSubscription` (one Idempotency-Key per attempt, reused on retry) → refresh `profileProvider` / `getSubscription` → `readOnlyAccessProvider.forget()`; cancelled, pending (Ask to Buy, slow card) and failure UX; sync on resume while pending | frontend-sr | 5.2, 4.2 | 1 d | medium | — |
| M7-5.4 | Entry points: paywall sheet "Ver planes" (flag ON only), Ajustes plan row → Planes or "Administrar suscripción" (`management_url`, platform fallback URL), billing-issue banner (Should), Registro subtitle (Should); flag ON/OFF widget tests | frontend-sr | 5.3 | 1 d | medium | — |
| M7-5.5 | `RevenueCatPurchasesGateway` with `purchases_flutter` 10.15.2 (ADR-0001 pin): configure with the user UUID after sign-in, `logIn` on account switch, never anonymous; **never `collectDeviceIdentifiers` / `setEmail` / `setDisplayName` / `setPhoneNumber` / `setAttributes`** (build-failing import / symbol check); iOS / Android project setup; public SDK keys per platform from build config | frontend-sr | 5.1 | 1.25 d | medium | **O6 SDK install**, O1 keys |
| **M7-6** | **Store, RevenueCat and legal setup** | | | **owner + 1.5 d devops** | | |
| M7-6.1 | RC project: iOS and Android apps, store credentials, entitlement `pro`, products, offering `default`, transfer behaviour "Transfer to new App User ID", two webhook integrations (staging: sandbox; production: both) with the Authorization header **and HMAC signing enabled on both**, v2 keys per environment | owner + devops-sr | O1, O2 | 0.5 d devops | — | **O1, O2** |
| M7-6.2 | Secret Manager versions (staging, then production), per-secret bindings verified, Cloud SQL IAM database users for named operators granted `cc_comp_admin`, and `terraform apply` with `subscriptions_enabled = true` | devops-sr | 0.3, 6.1 | 1 d | — | owner approval (deploy/apply) |
| M7-6.3 | Términos and Aviso de privacidad update (incl. the 90-day event retention and its purpose, RevenueCat as processor); App Store EULA choice; store listing subscription text | owner + lawyer, pm | — | owner | — | **O4** |
| **M7-7** | **QA, gates, docs** | | M7-3..M7-5 | **5.75 d** | | |
| M7-7.1 | **Done (2026-12-19), backend side:** `backend/cmd/api/subscriptions_e2e_integration_test.go` (real API wiring + worker reconcile job + rcfake, scenarios below §8). The app side is covered by the widget tests over `FakePurchasesGateway` (M7-5); no Flutter device E2E is built, and the store-sandbox device matrix is M7-7.3 (owner-gated). Original scope: Fake-backed E2E (backend + app against `cmd/rcfake`): purchase, renewal, cancel, refund, refund with no webhook (sweep), grace, billing retry, transfer, alias merge (`conflict_multi_user`), duplicate and out-of-order webhooks, RC down, RC `429` storm (breaker stays closed); flag ON/OFF; `demo_monetization` preset smoke | qa-sr | 5.4, 3.4 | 1.25 d | — | — |
| M7-7.2 | **Done (2026-12-19), local run, results in §8:** `loadtest/k6/subscription*.js`. k6 against the fake: webhook 50 rps × 5 min, sync and GET at budgets; p95/p99 vs §2 | qa-sr | 3.3, 4.2 | 0.5 d | — | — |
| M7-7.3 | Store sandbox matrix on devices (§8) | qa-sr | 5.5, 6.2 | 1.5 d | — | **O2, O5, O6, O7**, OB6 |
| M7-7.4 | **Done (2026-12-19):** `docs/modules/subscriptions.md`, MODULE doc final, runbook, c4 §5, data-model roles, CHANGELOG. Docs: MODULE doc final, `docs/modules/subscriptions.md`, runbook `subscriptions.md` (rotation, RC outage, comp with IAM login and typed confirmation, alias-conflict resolution in RC, re-enable, backlog, sweep lag), c4.md sequence to REST v2 (read outside the transaction), data-model roles (`cc_comp_admin`, `cc_audit_definer`), CHANGELOG | doc-writer | 7.1 | 0.5 d | low | — |
| M7-7.5 | Tech-lead gate | tech-lead | 7.1 | 0.5 d | — | — |
| M7-7.6 | Security gate, ASVS L3, threat-model verification column (T1–T13), rotation dry run on staging, comp CLI exercised through an IAM login | security | 7.1, 6.2 | 1.5 d | — | — |

**Totals:** backend ≈ 19 d, mobile 6.25 d, QA / gates / docs 5.75 d, devops 2.75 d →
**≈ 34 working days of effort, ≈ 17–19 elapsed** with the backend and mobile lanes in parallel,
plus owner lead time (Apple tax/banking and product review can take days: start O2/O3 now).
The security amendments (R1–R5, S1–S7) added ≈ 6.5 d: unique index and multi-user rule, daily
sweep, comp CLI hardening and audit table, read-outside-transaction ordering, inbox
minimization and deletion purge, RC bucket and breaker classification, secret bindings.

## 6. Dependency graph and critical path

```
M7-0.1 ─► M7-0.2 ─► M7-2.1 ─► M7-2.2 ─► M7-2.3 ─► M7-3.1 ─┐
   │         │                                            ├─► M7-3.3 ─► M7-4.5
   │         │        M7-1.1 ─► M7-1.2 ─► M7-3.2 ─────────┘     │
   │         │                              ├─► M7-3.4 ─► M7-4.4 (Should)
   │         │        M7-1.1 ─► M7-4.3 (comp CLI), M7-4.6 (deletion purge; also after 3.3)
   │         │                              └─► M7-4.1 ─► M7-4.2 ─┐
   │         └─► M7-5.1 ─► M7-5.2 ─► M7-5.3 ◄──────────────────────┘ ─► M7-5.4 ─► M7-7.1 ─► M7-7.4/7.5/7.6
   │                   └─► M7-5.5 ◄── O6 (SDK approval), O1
   └─► M7-0.3 ─► M7-6.2 ◄── M7-6.1 ◄── O1, O2                       M7-7.3 ◄── M7-5.5, M7-6.2, O5, O7
```

- **Critical path (no owner blocks):** 0.1 → 0.2 → 2.1 → 2.2 → 2.3 → 3.1 → 3.3 → 7.1 → 7.6
  (≈ 11 d). With owner items, the path becomes O2 (store products and agreements) → 6.1 → 6.2 →
  7.3 → 7.6.
- **Can start now** from `dev`, with no owner item: everything except 2.2's live smoke, 4.4's
  key scope, 5.5, 6.x and 7.3. The fakes make the whole flow demoable end to end in `dev`.
- **Parallel lanes** (Codex, disjoint files): backend data (M7-1) / backend domain + client
  (M7-2) / mobile (M7-5.1–5.2) from day 1 after 0.2.

## 7. Mobile design

- **Port first.** `lib/core/purchases/purchases_gateway.dart` (abstract), `fake_purchases_gateway.dart`;
  `lib/features/subscriptions/{application,presentation}` for `subscriptionStatusProvider`
  (`getSubscription`), `PurchaseController`, `PlanesScreen`. The RC adapter (M7-5.5) is the
  only file importing `purchases_flutter`; an archtest-style import check enforces it.
- **What the server decides vs the SDK.** The SDK lists packages and runs the store sheet. The
  app's access state comes only from `getMe` / `getSubscription` (T12); the SDK's local
  `CustomerInfo` is never used to unlock anything.
- **Screen content** (Cobalto, `Planes.dc.html`): header "Planes"; trial chip from `access`
  ("Prueba gratuita: quedan N días" or "Tu prueba terminó"); title "Tus impuestos claros, todo
  el año"; read-only explanation; one radio card per package (name, store price string, per-
  period label, "Equivale a {precio mensual} al mes" for yearly, savings badge "Ahorra N %"
  only if N ≥ 10, computed from store prices); perks list (copy only, AI quotas from ADR-0016);
  primary "Suscribirme"; secondary "Restaurar compras"; legal block; links.
- **Store-required legal copy** (es-MX, final wording in M7-6.3 by the lawyer; prices and
  periods are interpolated from the store package, never literals):
  - iOS: "Se cobra {precio} a tu cuenta de Apple al confirmar la compra. La suscripción se
    renueva automáticamente cada {periodo} por {precio}, salvo que la canceles al menos 24
    horas antes de que termine el periodo actual. Adminístrala o cancélala en Ajustes > Apple
    ID > Suscripciones."
  - Android: "Se cobra {precio} a tu cuenta de Google Play. La suscripción se renueva
    automáticamente cada {periodo} por {precio} hasta que la canceles. Puedes cancelarla en
    cualquier momento en Google Play > Pagos y suscripciones; conservas el acceso hasta el
    fin del periodo pagado."
  - Both: links "Términos y condiciones" (`terms`) and "Aviso de privacidad"
    (`privacy_notice_integral`) from `listLegalDocuments`; "Eliminar tu cuenta no cancela tu
    suscripción" in the account-deletion flow (PRD §5) and in Administrar.
- **Manage subscription.** `plan.management_url`, else iOS
  `https://apps.apple.com/account/subscriptions`, Android
  `https://play.google.com/store/account/subscriptions` (with `sku` and `package` when known),
  opened with `url_launcher` (already a dependency).
- **Flag.** With `module_subscriptions` OFF: no Planes route, the paywall sheet keeps today's
  text, the Ajustes row stays read-only (RD-9.1 behaviour).
- **Tests.** Widget tests with the fake for every `PurchaseOutcome`, golden light/dark ×1/×2,
  a11y guidelines, `takeAnnouncements` for purchase result and errors (PLAN FU5), flag ON/OFF.

## 8. QA plan and sandbox matrix (M7-7.3, both stores, staging)

| Case | Expected |
|---|---|
| Buy monthly (and weekly / yearly if in the offering) from trial | `pro` within 5 s via sync; webhook later is a no-op or `superseded` |
| Buy from read-only after trial | creates unlocked; no data change |
| Restore on a fresh install, same account | `pro` restored |
| Restore on another of our accounts, same store account | `TRANSFER`: B gains, A loses `pro` |
| Cancel auto-renew | `will_renew: false`, `pro` until expiry, then read-only |
| Accelerated renewal ×3 | `expires_at` moves forward each time |
| Billing failure (sandbox setting / Play test card "declined") | grace → `grace_period`; then `billing_retry` → read-only |
| Refund (Play console refund; App Store sandbox refund request) | read-only after RC `CANCELLATION` |
| Upgrade monthly → yearly | `PRODUCT_CHANGE`; plan shows yearly at the store's switch time |
| Duplicate and out-of-order deliveries (RC dashboard resend) | one inbox row; final state = RC's |
| Webhook secret rotation dry run | zero lost state; RC retries cover the HMAC window |
| Refund in the store console with the staging webhook integration paused | the daily sweep revokes `pro` within 24 h; mismatch metric +1 |
| Same store account `logIn` under two of our users (alias merge, via RC dashboard / patched build) | neither user has `pro`; `conflict_multi_user` alert |
| `cmd/comp` against staging without `-confirm=staging`, then with it | refused, then one comp row and one audit row with the IAM operator |
| Delete an account that received webhooks | its inbox rows are gone, its audit reasons read `redacted` |
| Flag OFF in staging with active `pro` | access kept; endpoints `404`; re-enable sweep re-reads |

### 8.1 Results of the fake-backed runs (M7-7.1, M7-7.2; 2026-12-19, local)

**M7-7.1 backend E2E** (`go test -tags=integration -run TestE2E_ ./cmd/api/`): real API wiring over
Postgres as `cc_app` and `cc_webhook`, the worker's `subscriptions_reconcile` job wired as
`cmd/worker` wires it, and the dev RevenueCat fake. Covered, each with the real access policy:
purchase → sync → `pro` (a read-only user creates again), renewal, cancel then expiry, refund
(next create `402 entitlement_required`; reads and deletes still work), **refund with no webhook
removed by the sweep** (with the `subscriptions_sweep_mismatch` `pro_revoked` alert), billing
grace (`grace_period`, access to RC's deadline), billing retry (no access, `billing_retry`),
transfer (source revoked before destination granted), alias merge (`conflict_multi_user` grants
none, alert fires), duplicate (6 concurrent deliveries → one inbox row) and out-of-order webhooks
(a stale purchase is `superseded` and does not bring `pro` back), RC down (webhook `200`, applied
by the worker once RC is back; sync `503`, held `pro` untouched), an RC `429` storm (8 consecutive
`429` syncs answer `503`, the breaker never opens, the next read works; a short `Retry-After` is
honoured once), flag ON/OFF (OFF: `404` on all three, held `pro` works, comp works, the re-enable
pass revokes a refund that happened while OFF) and the `demo_monetization` preset smoke
(`demo_core` hides the module; the preset turns it on and the purchase flow works). No real
RevenueCat call is made; every secret is generated at run time.

**M7-7.2 k6** (`loadtest/k6/README.md`; local API with `REVENUECAT_MODE=fake`, 30 seeded users,
Postgres 18 in a throwaway container, k6 v2.4.0; a laptop is not production capacity):

| Scenario | Load | p95 | p99 | Budget (§2) | Verdict |
|---|---|---|---|---|---|
| `getSubscription` | 20 rps × 2 min | 12.4 ms | 14.4 ms | ≤ 100 / ≤ 250 ms | pass |
| `syncSubscription` at its share | 0.5 rps × 2 min (new key each) | 30.6 ms | 35.2 ms | ≤ 1.5 s / ≤ 4 s | pass, 0 % errors |
| Webhook, inside the reserved budget | 1 rps × 2 min (121 events) | 34.5 ms | 40.9 ms | ≤ 1.5 s / ≤ 4 s | pass; every event processed inline |
| Webhook, **the 5-minute spec run** | 50 rps × 5 min (15,001 events, 32 client addresses) | 10.5 ms | 12.2 ms | ≤ 1.5 s / ≤ 4 s | pass, 0 % errors, all `200` |

Findings of the runs (none is a defect; two change what the plan says about capacity):

1. **A snapshot costs three RevenueCat requests** (customer, aliases, subscriptions), not one.
   The sync share (96 rpm) therefore holds about **32 syncs a minute** in total: at 1 rps the run
   answered `429 rate_limited` with `Retry-After` to 45 % of syncs (all 53 from the share's
   refusals, by design); at 0.5 rps there were none. The "one RC round trip" in §2 is three
   sequential requests, and the sweep share covers 57,600 users a day, not 170 k.
2. **At 50 rps the webhook answers fast because almost nothing is processed inline.** Only 73 of
   15,001 events were pulled in the run; 14,918 were stored as `failed_upstream` and left to the
   worker, because the reserved share holds about 72 pulls a minute (ADR-0019 D6 and D8 working
   as designed: `200`, nothing lost). The p95 above is therefore the **acceptance** latency; the
   inline-processing latency is the 1 rps row. Whether 50 rps is a realistic RevenueCat burst is
   an open question for the load model; the budget, not the API, is what saturates.
   **Follow-up (QA finding), fixed on `test/M7-7.1-7.4`:** the worker drained the backlog at
   **100 events per 5-minute run** (`backlogBatch`), whatever the budget would allow: the first
   run after the burst took the 100 oldest events in 1.3 s, and at that pace the 14,918 stored
   events took about 12 hours with the "backlog older than 15 min" alert firing throughout. The
   backlog phase now pages (100 rows per inbox read) until its time share or the shared budget
   ends it, with one pull per user per run across pages. **Real ceiling, from D8:** the reserved
   share is a 216-request bucket refilled at 216 a minute, full at the start of each 5-minute run
   unless webhooks spent it; the phase (40 % of the 4-minute run, 96 s) stops at the first
   refusal, so it pulls **about 72 distinct users per run** (216 / 3 requests per snapshot) plus
   the refill while it drains (3.6 requests, 1.2 pulls, a second): **≈ 860 users an hour, ≈ 20 k
   a day**. The unit is users, not events: the k6 burst (15,001 events from 30 users) now drains
   in one run; 15 k events from 15 k distinct users would still take ≈ 17 h. If that load is
   realistic, the lever is D8 (a larger reserved share, or the backlog waiting for tokens inside
   its 96 s: ≈ 72 + 1.2 × 96 ≈ 185 users per run), an ADR amendment, not the worker.
3. The webhook's per-client edge limit is 300 requests a minute, so one source cannot send 50 rps
   (5 rps per client): the run used 32 simulated client addresses (`TRUSTED_PROXY_HOPS=1`).
   RevenueCat delivers from a small set of addresses; with fewer than 10 sources a sustained burst
   would be answered `429` and retried by RevenueCat. Check RevenueCat's egress addresses when O1
   lands and size the limit then.

## 9. Threat model (summary; full model in [threat-model-M7-subscriptions.md](../security/threat-model-M7-subscriptions.md))

| Threat | Mitigation (ADR-0019) |
|---|---|
| Forged webhook | Bearer **and** HMAC everywhere but `dev` (no bearer-only mode), strict header parser, constant time; payload never trusted for state (pull) |
| Replay | Event-id PK, HMAC timestamp window, convergent pull, monotonic guard |
| `app_user_id` spoofing and alias merge | Payload only selects whom to re-read; sync uses the JWT subject; UUID + existence filter; more than one of our users on one RC customer → grant none + alert; unique index on the RC subscription id for `pro` |
| Refund not revoking (incl. lost deliveries) | No per-event logic; pull deletes `pro`; near-expiry reconcile; daily re-read of every active `pro` user within 25 % of the RC budget |
| Receipt sharing | RC "Transfer to new App User ID", transfers revoke before they grant, unique index, transfer alert |
| Out-of-order / slow reads | RC read outside the transaction, `rc_state_at` = request-sent instant, short locked transaction |
| Comp abuse / repudiation | Operator from the authenticated DB login, dry run + typed confirmation, second confirmation for `-forever`, append-only audit row in the same transaction, reason never logged |
| Secret leakage | One Secret Manager binding per secret and service account, separate API / worker SAs, least-privilege v2 key, rotation runbook, redacting `Secret` type, gitleaks |
| Endpoint redirection / fake in production | Constant RC base URL, fake refused outside `dev`, `cmd/rcfake` not in production images |
| RC rate-limit DoS | Shared token bucket with reserved shares; `429` / `404` never open the breaker |
| PII in logs and inbox | Keyed user hash only, header redaction, allowlisted projection (no raw body), 90-day purge, per-user purge on account deletion, log-capture tests |

## 10. Owner-gated items (the only open questions)

| ID | Item | Unblocks | Until then |
|---|---|---|---|
| **O1** | **RevenueCat account**: project, iOS + Android apps, v2 secret keys (staging, production), public SDK keys, webhook integrations with HMAC signing enabled (available on any integration; required, ADR-0019 D5) | M7-2.2 live smoke, M7-4.4, M7-5.5, M7-6.1 | `rcfake`, `FakePurchasesGateway` |
| **O2** | **Store products and prices (OB1)**: subscription group / base plans `cc_pro_weekly`, `cc_pro_monthly`, `cc_pro_yearly` in MXN. Recommendation: monthly 299 MXN and yearly 2,990 MXN (the Cobalto design); weekly — recommend **not at launch** (it undercuts monthly and adds review surface), but the code shows whatever the offering holds | M7-6.1, M7-7.3 | Fake offering with three packages |
| **O3** | **Store tax and banking**: Apple Paid Applications Agreement (tax forms, bank account, Small Business Program enrollment recommended for 15 %), Google Play payments profile / merchant account | Sales in either store | Sandbox only (Apple sandbox works only once the agreement is active) |
| **O4** | **Términos and Aviso de privacidad update** (lawyer, Q10): auto-renewal, cancellation through the store, refunds handled by the store, RevenueCat / Apple / Google as processors, what is shared (user UUID, purchase data), **the 90-day retention of subscription-event records and its purpose** (proving and replaying subscription changes; deleted with the account), and the 2-year retention of entitlement audit records; EULA choice in App Store Connect | M7-6.3, REL-07, production flag ON | Draft copy in the app behind the flag |
| **O5** | **Apple Developer + Google Play Console accounts (OB7)** — prerequisite of O2/O3 | M7-6.1, M7-7.3 | — |
| **O6** | **Approve installing `purchases_flutter`** (third-party install; pinned 10.15.2 in ADR-0001, re-checked for the latest patch at install time) | M7-5.5 | Fake gateway; full UI and flow built and tested |
| **O7** | **Sandbox testers**: App Store Connect sandbox accounts and Play license testers (owner's emails, not committed anywhere) | M7-7.3 | Fake-backed E2E (M7-7.1) |
| **O8** | **Production enablement**: Secret Manager values, `terraform apply`, Cloud SQL IAM database users for the named comp operators, flag ON in staging then production (each is an owner-approved deploy) | Launch | Flag OFF; trial and `comp` work |

Everything else in this plan is decided (ADR-0019).

## 11. Mapping from PLAN-control-contable §M7

| Old | New |
|---|---|
| M7-01 | M7-0.2 |
| M7-02 | M7-1.1, M7-1.2 |
| M7-03 | M7-2.1, M7-3.2 |
| M7-04 | M7-2.2, M7-2.3 |
| M7-05 | M7-3.1, M7-3.3 (RC down → `200` + worker retry, ADR-0019 D6) |
| M7-06 | M7-4.1, M7-4.2 |
| M7-07 | M7-3.4 |
| M7-08 | M7-5.1–5.3, M7-5.5 |
| M7-09 | M7-5.4 |
| M7-10 | M7-6.1, M7-6.2 |
| M7-11 | flag already registered; ON/OFF tests live in each subtask; preset smoke in M7-7.1 |
| M7-12 | M7-7.1–7.3 |
| M7-13, M7-14, M7-15 | M7-7.5, M7-7.6, M7-7.4 |

## 12. Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Apple agreements / product review take days or weeks | Launch slips | O3 and O5 started now; all code proven against fakes; Android-first sandbox if Play is ready first |
| RC REST v2 shape differs from the docs read on 2026-12-19 | Client rework | M7-2.2 re-checks docs first; the fake is generated from the same notes and updated together; live smoke as soon as O1 lands |
| RC active-entitlement read briefly empty around a renewal (reported by RC users) | A renewing user flickers to read-only | Never delete `pro` from a read whose subscription still says `gives_access` with a future period end; the reconcile re-reads near expiry; covered by a domain test |
| HMAC signing misconfigured in an RC integration | Every delivery `401` | RC can sign any integration and HMAC is required (no bearer-only mode); M7-6.1 checklist enables it on both integrations; the `webhook_auth_failed` alert fires within 5 min; the daily sweep and sync cover the gap |
| Alias-merge conflicts hit legitimate users (shared device, family) | Those users lose `pro` until support acts | Alert at the first occurrence, runbook step in RC, comp as a temporary bridge (audited) |
| Daily sweep outgrows its 120 rpm share | Sweep period > 24 h | Lag metric and alert; capacity ≈ 57,600 active `pro` users per day (120 rpm ÷ 3 requests per snapshot × 1,440; the earlier 170 k counted one request per read); revisit with RC then |
| Sandbox purchases accepted in production (App Review) | Small free-access window | Flagged rows, alert > 5, accelerated sandbox renewals |
| App Review rejection (3.1.2 copy, restore, EULA) | Resubmission | M7-AC8, REL-07 checklist, lawyer copy in O4 |
| Webhook lag up to ≈ 2 h for cancellations | Refund revocation lag | Acceptable (PRD); near-expiry reconcile; sync on app resume |
| Signing-secret rotation window | Refused deliveries for minutes | RC retries ≈ 80 min; reconcile; documented in the runbook |

## 13. Status (2026-12-19)

| Story | Status | Merged as |
|---|---|---|
| M7-0 Spec, contract and config | Merged: plan, ADR-0019 and threat model (#325); contract 0.22.0, module spec and config (#326, #328). Security BLOCK items R1–R5, S1–S7 applied | #325, #328 |
| M7-1 Data | Merged: migrations, `cc_comp_admin`, `cc_webhook`, definers, pools | #329 |
| M7-2 Domain, RC client, fake | Merged: domain, REST v2 client, shared budget, `rcfake` and `cmd/rcfake` | #331 |
| M7-3 Ingestion | Merged: webhook, inbox, `SyncUser`, reconcile worker, daily sweep | #335 |
| M7-4 User API, operations, observability | Merged: 4.1, 4.2, 4.3, 4.5, 4.6 (`getSubscription`, `syncSubscription`, `cmd/comp`, alerts, account-deletion purge). **4.4 deferred** (RC customer deletion needs O1's `read_write` key and an outbox). Security I3 (central comp detection) is a follow-up | #337 |
| M7-5 Mobile | Merged: 5.1–5.4 (Planes, purchase and restore flow, entry points) behind the fake gateway. **5.5 blocked on O6** (`purchases_flutter` install approval) | #334 |
| M7-6 Store, RC and legal setup | **Blocked on the owner** (O1–O5) | — |
| M7-7 QA, gates, docs | **7.1, 7.2, 7.4 merged** (§8.1). Epic gate fixes (code M1, M2, m1–m4; security L1–L3) on `fix/M7-epic-gate-fixes`: contract migration 1300, sweep over grace holders (1200), sampled auth-failure log. **7.3 blocked on O2, O5, O6, O7** (devices and sandbox accounts). 7.5 (tech lead) and 7.6 (security, ASVS L3, rotation dry run on staging, comp through an IAM login) are gate reviews that wait on the epic PR and, for 7.6, on M7-6.2 | #338, #339 |

**Open, owner-gated:** O1 RevenueCat account and keys · O2 store products and prices · O3 store
tax and banking · O4 Términos and Aviso update · O5 Apple and Google accounts · O6 approve
`purchases_flutter` · O7 sandbox testers · O8 production enablement (secrets, `terraform apply`,
IAM operators, flag ON). Work they block: M7-4.4, M7-5.5, M7-6, M7-7.3 and every live check
(real RevenueCat shapes, the device sandbox matrix, alias-conflict tooling in RevenueCat).
