# Module M7: Subscriptions

| | |
|---|---|
| Flag | `module_subscriptions` (OFF by default, seeded by the baseline migration, **no prerequisites**). Preset: `demo_monetization` (and `demo_full`). See [Flags, prerequisites and presets](#flags-prerequisites-and-presets) |
| Spec | [MODULE-subscriptions.md](../project-specs/MODULE-subscriptions.md) (rules, outcomes, configuration, REST v2 mapping), [PLAN-subscriptions.md](../project-specs/PLAN-subscriptions.md) (stories, budgets, QA matrix, owner-gated items) |
| Design | [ADR-0019](../adr/0019-subscriptions-revenuecat.md) (D1–D12), [threat model M7](../security/threat-model-M7-subscriptions.md) (T1–T13), [ADR-0011](../adr/0011-access-and-authorization.md) §1–3 (the access policy only reads) |
| Contract | [`docs/api/openapi.yaml`](../api/openapi.yaml), tag `Subscriptions`, `x-module: module_subscriptions`: `getSubscription`, `syncSubscription`, `receiveRevenueCatWebhook`, frozen in 0.22.0. Reference generated from it: [API reference](#api-reference) |
| Status | **Built and proven against fakes** (M7-0..M7-5.4, M7-7.1, M7-7.2, M7-7.4). **Not live**: no RevenueCat account, store product, device purchase or `purchases_flutter` yet (owner-gated O1–O8, see [Known limits](#known-limits-and-follow-ups)). Tech-lead (M7-7.5) and security (M7-7.6, ASVS L3) gates **pending** ([Gates](#gates)) |
| Operations | [subscriptions runbook](../runbooks/subscriptions.md): comp CLI, secret rotation, RevenueCat outage, alias conflict, re-enable, backlog and sweep lag, capacity, alerts · [deploy-gcp](../runbooks/deploy-gcp.md) (secrets, IAM operators, `deployment_marker`) |
| Code | `backend/internal/subscriptions/` (`domain`, `usecase`, `adapter/http`, `infra/{rcv2,rcfake,store,userhash}`), `backend/cmd/internal/subscriptions` (the write path shared by API and worker), `backend/cmd/api/subscriptions.go`, `backend/cmd/worker/subscriptions.go`, `backend/cmd/comp`, `backend/cmd/rcfake`, migrations `20261220000100`..`20261220001100`, `mobile/lib/features/subscriptions/`, `mobile/lib/core/purchases/`, `loadtest/k6/subscription*.js` |

## What the user sees

The store sells three plans (weekly, monthly, yearly; the app shows whatever the current
RevenueCat offering holds). One subscription covers every taxpayer of the account. Nothing is
ever deleted when access ends: the user goes **read-only** and keeps reading, deleting and
restoring.

- **Planes** (Cobalto): reached from the paywall sheet's "Ver planes" and from the Ajustes plan
  row. Each plan shows the store's title, length and price, the store-required auto-renewal
  copy for the platform, links to Términos y condiciones and Aviso de privacidad, and
  **Restaurar compras**. The yearly plan is preselected; the savings badge is computed from the
  store prices and shown only at 10 % or more.
- **After a purchase or restore** the app calls `syncSubscription`, refreshes the status and
  lifts the read-only state. A cancelled sheet, a pending purchase (Ask to Buy) and a failure
  each have their own message.
- **Administrar suscripción** (Ajustes, for a store plan) opens the store's management page
  (`management_url`, else the platform's default). Deleting the account does not cancel the
  store subscription, and says so.
- A user who bought and then lost access (refund, expiry, billing retry) sees the read-only
  explanation again; billing **grace** keeps `pro` until RevenueCat's deadline and the plan reads
  `grace_period`.
- With the flag OFF none of this appears: the paywall keeps its old text and the plan row is read-only.

Until the owner approves `purchases_flutter` (O6) the app runs on a `PurchasesGateway` port with
a fake; the server side below is complete.

## How access is decided

RevenueCat is the source of truth and we keep a derived cache (ADR-0019 D1). **The webhook and
the app's sync are signals, never state**: each one only triggers a read of the customer from
RevenueCat REST v2, and the result of that read is what creates, updates or removes `pro`
([sequence](../architecture/c4.md#5-revenuecat-webhook-and-sync-flow)).

| Source | Does | Never |
|---|---|---|
| `POST /v1/webhooks/revenuecat` | Stores an allowlisted projection and the body digest in the inbox, then pulls the named users inline | Trusts the body for state, stores the raw body, answers `503` because RevenueCat is down |
| `POST /v1/subscription/sync` | Pulls the **caller** (id from the token, no body), `Idempotency-Key` required | Answers `409`; pulls twice for one key |
| Worker `subscriptions_reconcile` (every 5 min) | Retries the inbox backlog, re-reads users near expiry, re-reads every row after a flag re-enable, **sweeps every `pro` holder (active or in billing grace) once a day** | Writes through the API's pool or reads users it was not handed by a definer |
| `cmd/comp` | Grants and revokes complimentary `comp` with an audit row | Touches RevenueCat state; is removed by a pull |

- **Order and idempotency.** The read happens first, outside any transaction, and records the
  instant the request was sent; a state write applies only when that instant is newer than the
  stored one. Duplicate event ids are one inbox row; a stale event is `superseded`.
- **Refund, grace, billing retry, expiry, product change, transfer** need no per-event logic:
  each triggers a pull and the pull says whether `pro` is active and until when. `active` and
  `grace_period` grant until RevenueCat's finite end; billing retry, paused, expired and no
  entitlement do not.
- **One RevenueCat subscription, one of our users.** A customer whose id and aliases match two
  of our users grants none (`conflict_multi_user`, with an alert); a `TRANSFER` revokes the
  source before it grants the destination; a unique index backs both.
- **Sandbox.** Accepted outside production with a 24 h cap on access; in production only for
  allowlisted reviewers (keyed hashes), same cap.
- **RevenueCat down.** A held `pro` stays until its `ends_at`; the webhook still answers `200`
  and the worker retries; sync answers `503` and the app keeps its last status. RevenueCat's
  `429` and `404` never open the circuit breaker.

## Flags, prerequisites and presets

| Flag OFF | Effect |
|---|---|
| `module_subscriptions` | The three operations answer `404 not_found` before authentication, body parsing or rate limiting, the webhook included; absent from `GET /v1/flags`; the app shows no "Ver planes". **Kept**: held `pro` rows keep working until their end, trial rules, comp grants, all data. **Lost while OFF**: RevenueCat's deliveries are refused; the re-enable pass repairs it ([runbook](../runbooks/subscriptions.md#re-enable-module_subscriptions)) |

- Presets: `demo_monetization` (demo_core plus this module) and `demo_full`; `demo_core` leaves it
  out (`TestE2E_demoMonetizationPreset`).
- Budgets, per user (ADR-0005): `subscription_reads` 600/h, `subscription_syncs` 30/h; per client
  at the edge: the webhook 300/min. All answer `429 rate_limited` with `Retry-After`. One
  RevenueCat snapshot costs three requests against the shared bucket (432 rpm self-cap; reserved
  216 for webhook and backlog, 96 for sync, 120 for the sweep), so the sync share holds about
  **32 syncs a minute** in total and the webhook share about **72 pulls a minute**
  ([capacity](../runbooks/subscriptions.md#capacity-and-load-test-results)).
- Configuration (12-factor, validated at boot, fail closed outside `dev`) and the secrets: [MODULE §3.3](../project-specs/MODULE-subscriptions.md#33-configuration).
  `REVENUECAT_MODE=fake` and `cmd/rcfake` exist only with `APP_ENV=dev` and are absent from
  production images.
- **Enable in a shared environment** only when the owner-gated items hold: RevenueCat project
  and keys (O1), store products (O2), the legal update (O4), Secret Manager values and the IAM
  operators (O8), the security gate passed, and the device matrix run (M7-7.3). Staging first.

```sh
make -C backend flags ARGS="enable module_subscriptions"
make -C backend flags ARGS="apply-preset demo_monetization"   # local demo
```

## API reference

The three operations, their schemas, parameters and examples live only in the contract. Render
them instead of copying them here:

```sh
make api-docs             # build/api-docs/index.html, rendered from docs/api/openapi.yaml (tag Subscriptions)
make api-error-tables     # regenerate the error table below after a contract change
make mock                 # Prism mock of the contract, for the app without a backend
```

Reading notes the reference states but that are easy to miss:

- `getSubscription` returns the frozen `AccessSummary` (the same shape as `getMe`), a nullable
  `plan` and a nullable `synced_at`: a user who never synced is `plan: null`, never an error.
- `syncSubscription` takes **no body** (any body is `400`) and a required `Idempotency-Key`. The
  same key within 24 h replays the stored status without calling RevenueCat; concurrent requests
  with one key make one read. `503 upstream_unavailable` means RevenueCat could not be reached
  or the breaker is open: keep the last status and offer a retry.
- `receiveRevenueCatWebhook` is **not** user-authenticated: bearer secret and
  `X-RevenueCat-Webhook-Signature` (HMAC over `<t>.<raw body>`, 5-minute window), one `401` for
  every authentication failure. `200` covers stored, processed, superseded, skipped and
  duplicate; `503` is only for our own database being down.

When this page and `openapi.yaml` disagree, the contract wins and this page is the bug.

## Errors

Every error uses the single envelope `ErrorResponse`; all responses carry `Cache-Control:
no-store`. The table below is **generated from the contract** by `make api-error-tables`; do not
edit it by hand. CI (`make api-error-tables-check`) fails when it differs from `openapi.yaml`.

<!-- BEGIN GENERATED error-table module_subscriptions -->
| Operation | Endpoint | HTTP | `error.code` | When |
|---|---|---|---|---|
| `getSubscription` | `GET /v1/subscription` | 401 | `unauthorized` | Missing, invalid or expired credentials. |
| `getSubscription` | `GET /v1/subscription` | 404 | `not_found` | Resource does not exist, belongs to another user, or its module is disabled. |
| `getSubscription` | `GET /v1/subscription` | 429 | `rate_limited` | Rate limit exceeded. |
| `getSubscription` | `GET /v1/subscription` | 500 | `internal_error` | Unexpected server error. |
| `syncSubscription` | `POST /v1/subscription/sync` | 400 | `validation_failed` | Input does not match the contract. |
| `syncSubscription` | `POST /v1/subscription/sync` | 401 | `unauthorized` | Missing, invalid or expired credentials. |
| `syncSubscription` | `POST /v1/subscription/sync` | 404 | `not_found` | Resource does not exist, belongs to another user, or its module is disabled. |
| `syncSubscription` | `POST /v1/subscription/sync` | 429 | `rate_limited` | Rate limit exceeded. |
| `syncSubscription` | `POST /v1/subscription/sync` | 500 | `internal_error` | Unexpected server error. |
| `syncSubscription` | `POST /v1/subscription/sync` | 503 | `upstream_unavailable` | Dependency unavailable (database, RevenueCat); retry later. |
| `receiveRevenueCatWebhook` | `POST /v1/webhooks/revenuecat` | 400 | `validation_failed` | Input does not match the contract. |
| `receiveRevenueCatWebhook` | `POST /v1/webhooks/revenuecat` | 401 | `unauthorized` | Missing, invalid or expired credentials. |
| `receiveRevenueCatWebhook` | `POST /v1/webhooks/revenuecat` | 404 | `not_found` | Resource does not exist, belongs to another user, or its module is disabled. |
| `receiveRevenueCatWebhook` | `POST /v1/webhooks/revenuecat` | 413 | `payload_too_large` | Webhook body exceeds 64 KiB. |
| `receiveRevenueCatWebhook` | `POST /v1/webhooks/revenuecat` | 429 | `rate_limited` | Rate limit exceeded. |
| `receiveRevenueCatWebhook` | `POST /v1/webhooks/revenuecat` | 500 | `internal_error` | Unexpected server error. |
| `receiveRevenueCatWebhook` | `POST /v1/webhooks/revenuecat` | 503 | `upstream_unavailable` | The database is unavailable; RevenueCat should retry the delivery. |
<!-- END GENERATED error-table module_subscriptions -->

## Tests and QA

| Level | What | Where |
|---|---|---|
| Unit | Domain mapping and resolution (tables), use cases over fakes | `internal/subscriptions/{domain,usecase}` |
| Integration | Real Postgres: RLS and role isolation, store, definers, shared budget, account deletion, worker job as wired | `internal/subscriptions/infra/*`, `cmd/api`, `cmd/worker` (`-tags=integration`) |
| Contract | Every operation against the OpenAPI document, flag ON and OFF | `cmd/api/subscriptions_*contract_integration_test.go` |
| **Lifecycle E2E (M7-7.1)** | The real API wiring, the worker's reconcile job and rcfake: purchase, renewal, cancel, refund, refund with no webhook (sweep), grace, billing retry, transfer, alias merge, duplicate and out-of-order webhooks, RevenueCat down, a `429` storm, flag ON/OFF, the `demo_monetization` preset | `cmd/api/subscriptions_e2e_integration_test.go` |
| App | Widget tests over `FakePurchasesGateway` for every purchase outcome, goldens, a11y, flag ON/OFF | `mobile/test/features/subscriptions/` |
| **Load (M7-7.2)** | k6 against the fake: webhook 50 rps × 5 min, sync and GET at budget; results and findings in [PLAN §8.1](../project-specs/PLAN-subscriptions.md#81-results-of-the-fake-backed-runs-m7-71-m7-72-2026-12-19-local) | `loadtest/k6/subscription*.js` |
| Devices | Store sandbox matrix, both stores (PLAN §8) | **M7-7.3, owner-gated** (O2, O5, O6, O7) |

## Gates

| Gate | Verdict | Notes |
|---|---|---|
| M7-7.1 QA, fake-backed E2E | **Pass** (backend). App covered by widget tests; no device E2E | See Tests |
| M7-7.2 load against the fake | **Pass** against §2's budgets, with two capacity findings | PLAN §8.1: three RevenueCat requests per snapshot; at 50 rps almost every webhook is stored for the worker (still `200`) |
| M7-7.5 tech lead | **Pending**: waits for the epic PR | |
| M7-7.6 security, ASVS L3 | **Pending**: needs staging (rotation dry run, comp through an IAM login) | Threat model T1–T13 verification column |
| M7-7.3 store sandbox matrix | **Blocked** on O2, O5, O6, O7 | |

## Decisions

Full text in [ADR-0019](../adr/0019-subscriptions-revenuecat.md).

| # | Decision | Effect |
|---|---|---|
| D1 | RevenueCat is the source of truth; we keep a derived cache | The webhook body is a signal, never state |
| D2 | Poke and pull | One write path, `SyncUser`; the read is outside the transaction |
| D3 | Ordering by the request-sent instant, advisory lock per user | Duplicates and out-of-order deliveries converge |
| D4 | A dedicated `cc_webhook` pool and role | The API role cannot write `pro` |
| D5 | Bearer and HMAC on every non-dev environment, rotation without downtime | [Rotation](../runbooks/subscriptions.md#secret-rotation) |
| D6 | Webhook answers `200` once stored | RevenueCat down never becomes a `503` |
| D7 | Sandbox capped at 24 h, production only for allowlisted reviewers | |
| D8 | Shared token bucket with reserved shares; `429` and `404` never open the breaker | Capacity table above |
| D10 | `comp` through an operator CLI with the operator's own login, dry run, typed environment | [Comp](../runbooks/subscriptions.md#comped-entitlements-cmdcomp) |

## Known limits and follow-ups

- **Nothing here has touched real RevenueCat, App Store or Google Play.** Built and tested against
  `cmd/rcfake`, whose shapes come from RevenueCat's v2 documentation read on 2026-12-19. The
  client is to be re-checked against the live API as soon as O1 lands; expect small shape fixes.
- **Device sandbox matrix (M7-7.3)** is the only proof that a real purchase, restore, renewal,
  refund and billing failure reach `pro` and back. It needs O2, O5, O6 and O7.
- **M7-4.4 deferred**: account deletion does not yet delete the RevenueCat customer (needs the
  `read_write` key from O1 and an outbox). Deleting the account purges our inbox rows and redacts
  the audit reasons, but RevenueCat keeps its own record.
- **Capacity.** A snapshot is three requests (see the runbook). If launch traffic outgrows the
  sync share (about 32 syncs a minute) or the reserved share (about 72 webhook pulls a minute),
  users see `429` on sync and deferred (not lost) webhook processing. Re-tune the shares with
  RevenueCat's real limits. The webhook's per-client edge limit (300/min) assumes several
  RevenueCat source addresses: check them with O1.
- **Backlog drain pace.** The worker retries 100 stored events per 5-minute run, so a webhook
  burst of thousands takes hours to drain (and trips the 15-minute backlog alert) although the
  RevenueCat budget would allow far more. Follow-up for backend-sr (raise `backlogBatch`, or
  loop until the share is spent) before launch; found by the 50 rps run, PLAN §8.1.
- **Alias-conflict resolution in RevenueCat** is written from RevenueCat's documented behaviour
  and has not been exercised: verify what its dashboard and support can separate during M7-7.3.
- **Pull-path conflicts are logged, not stored** (hashes only): the investigation depends on log
  retention of at least 90 days.
- **Rotating `PUSH_TOKEN_INDEX_PEPPER` changes every user hash**: recompute the sandbox
  allowlist in the same change.
- Security follow-up I3 (central comp detection), a billing-issue banner on Inicio and the
  Registro subtitle are Should-haves not built.
- Out of scope: store intro offers or free trials, promo codes, web checkout, family sharing,
  per-taxpayer pricing, cancelling or refunding a purchase from our side.
