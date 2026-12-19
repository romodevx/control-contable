# Threat model — M7 subscriptions (RevenueCat)

Status: **Design review** · Date: 2026-12-19 · Scope: M7-0.1 / [ADR-0019](../adr/0019-subscriptions-revenuecat.md) ·
Level: **OWASP ASVS 5.0 L3** (payments). Controls cite ASVS 5.0 sections
(`~/.claude/standards/asvs-checklist.md`); the security gate (M7-7.3) records each
requirement's verdict.

## System and trust boundaries

```
Mobile app ──(store sheet)──▶ App Store / Google Play ──▶ RevenueCat
    │  purchases_flutter (public SDK key, appUserID = our user UUID)          │
    │                                                                         │ webhook (Bearer + HMAC)
    ▼  bearer JWT                                                             ▼
 API (cc_app pool) ── GET /v1/subscription      API: POST /v1/webhooks/revenuecat (no user principal)
 API (cc_webhook pool) ── POST /v1/subscription/sync ──▶ RC REST v2 (secret key) ◀── worker reconcile (cc_webhook)
                                   PostgreSQL: subscriptions (RLS), entitlements (RLS per kind), revenuecat_events (service-only)
```

- **Assets:** the `pro` entitlement (revenue integrity), users' plan state, the three RC
  secrets (webhook bearer, webhook signing secret, v2 secret key), the `cc_webhook` database
  credential, the raw event payloads (store transaction ids, country, price), audit trail.
- **Actors:** a paying user; a non-paying user trying to get `pro`; an internet attacker
  hitting the public webhook; an attacker holding a leaked secret; a malicious or compromised
  device (rooted, patched SDK); an operator (comp grants); RevenueCat itself (trusted for
  state, not for availability).
- **Trust decisions:** the webhook body is **untrusted for state** (it only names users to
  re-read). RC REST v2 responses fetched with our secret key over TLS are trusted for state.
  The device is untrusted: the client paywall is UX only, and `402` is enforced server-side
  (PRD §7). The user id used for a sync comes from the verified JWT only.

## STRIDE analysis

| # | STRIDE | Threat | Mitigations | ASVS 5.0 L3 | Verification |
|---|---|---|---|---|---|
| T1 | **Spoofing** | **Forged webhook**: an attacker posts a fabricated `INITIAL_PURCHASE` for their own user id | (1) Bearer secret, constant-time compare (`crypto/subtle`), current + previous only; (2) HMAC-SHA256 signature over `t.raw_body`, `hmac.Equal`, ±5 min; both required outside `dev`; one indistinguishable `401`. (3) Even an authenticated body cannot grant: state comes only from an RC v2 read with our key (ADR-0019 D2). (4) Router authenticates the operation only with `revenueCatWebhookSecret`; a user JWT never satisfies it and the webhook secret never yields a user principal (ADR-0011 §2) | V4.1, V6.3 (general authentication security), V13.2 (authenticated backend communication), V8.2, V11.2 (vetted primitives), V2.3 (business logic cannot be bypassed) | Unit: table of wrong/missing/expired/previous secret and signature; contract test `401` body identical for each cause; integration: a validly signed event whose RC fake says "no entitlement" leaves `pro` absent |
| T2 | **Tampering / Repudiation** | **Replay** of a captured genuine delivery (same or altered body) | Event id PK + `ON CONFLICT DO NOTHING` (same id → no-op); altered body breaks the HMAC; signature timestamp window 5 min; processing is a pull, so even a successful replay converges to RC's *current* state; monotonic `rc_state_at` guard | V2.3, V4.1, V11.2, V15.4 (safe concurrency) | Integration: deliver the same event twice and concurrently (50 goroutines) → one row, one pull; replay with stale `t` → `401`; out-of-order pulls → newer state survives |
| T3 | **Spoofing / Elevation** | **User id spoofing via `app_user_id`**: a device configures the SDK with another user's UUID, or a crafted event names a victim | Webhook `app_user_id` only selects whom to re-read; RC v2 state for that id is what applies, so naming a victim can at most refresh the victim's true state. Sync ignores any client-sent id and uses the JWT subject. Non-UUID or unknown ids are stored and skipped. A device buying under a victim's UUID pays for the victim (no gain); a device cannot move another store account's purchase to itself (store receipts are bound to the store account; RC transfer moves it only on that account's restore). User ids are not exposed to other users (no endpoint returns another user's id) | V8.2, V8.3 (operation-level authz), V2.2 | Unit: id resolution (UUID filter, aliases, transfers); contract test: sync with a body or query naming another user is rejected (`400`, schema has no body) and only the principal is pulled; RLS isolation tests on `subscriptions` |
| T4 | **Elevation / Tampering (business logic)** | **A refund does not revoke access**, or a chargeback / billing failure keeps `pro` | No per-event logic: `CANCELLATION` (`CUSTOMER_SUPPORT`), `EXPIRATION`, `BILLING_ISSUE` all trigger a pull; no active `pro` in RC → `pro` row deleted in the same transaction; `in_billing_retry` → no access; grace only while RC's `expires_at` says so; reconcile job re-reads users near or past expiry (a lost refund webhook is still caught); `pro.ends_at` always finite (CHECK) | V2.3, V2.1 (documented business rules), V15.4 | Domain table tests for every RC state (refund, refund reversed, grace, billing retry, paused, expired, product change, transfer, two stores); integration with the fake: refund event → next `createIncome` answers `402` |
| T5 | **Elevation** | **Receipt sharing**: one store account restores on many of our accounts to give them all `pro` | RC transfer behaviour set to **"Transfer to new App User ID"** (owner sets it in the RC project, M7-6.1): a restore moves the purchase, and the `TRANSFER` webhook revokes the source in our DB (ADR-0019 D3). Only one of our users holds a given store subscription at a time. Metric + alert on > 3 transfers of the same store subscription in 30 days (support abuse review) | V2.3, V2.4 (anti-automation) | Integration with the fake: restore on user B → A loses `pro`, B gains it; alert rule test in Terraform plan |
| T6 | **Information disclosure** | **Secret leakage** (webhook bearer, signing secret, RC v2 key, `cc_webhook` DSN) via repo, image, logs, client bundle or crash reports | All four in Secret Manager only, one accessor binding per workload (API only; worker gets v2 key + DSN, not the webhook secrets); never in Terraform state (versions added by hand, deploy-gcp runbook §4); `config.Secret` type redacts on print; gitleaks in CI; the app holds only the **public** SDK key (by design public, read-only on its own customer); v2 key least privilege (`customer_information:customers:read`); separate keys per environment; rotation every 180 days and on suspicion (ADR-0019 D5); test fixtures generate secrets at runtime (no secret-like literals, GitGuardian) | V13.3 (secret management), V13.4, V14.2, V16.2 | Config tests: missing secret outside `dev` fails boot; log-capture test: no secret or `Authorization` / signature header value in any log line; Terraform test: accessor bindings per workload |
| T7 | **Information disclosure** | **PII in logs** or over-retention of raw payloads | Logs carry event id, type, environment, outcome and a keyed hash of the user id, never the raw payload, store transaction ids, prices, country or headers; request logger drops `Authorization` and `X-RevenueCat-Webhook-Signature`; `revenuecat_events` is service-only (no RLS read path, no `cc_app` grant), purged after 90 days; account deletion cascades `subscriptions`; RC is listed as a processor in the aviso de privacidad (owner, M7-6.4); we never set RC subscriber attributes (no email, name or RFC sent to RC) | V14.1, V14.2, V16.2, V16.4 | Log-capture test over webhook, sync and reconcile; grant test: `cc_app` cannot select `revenuecat_events`; purge job integration test |
| T8 | **Denial of service** | Webhook flood or oversized bodies exhaust the API, the DB pool or the RC 480 rpm budget | Edge per-client limit on the webhook operation (300/min); 64 KiB body limit before parsing; auth before any DB work; inbox insert is one indexed write; pulls coalesced per user per worker run; per-user sync budget (30/h) with `429` + `Retry-After`; RC client circuit breaker; separate `cc_webhook` pool with its own max connections so a flood cannot starve `cc_app` | V2.4, V4.1, V13.2 | k6 (M7-7.2): 50 rps signed webhooks for 5 min, p95 ≤ 1.5 s, zero 5xx, `cc_app` p95 unaffected; unit: limiter config |
| T9 | **Repudiation** | A user disputes a charge or access change; an operator comp grant is untraceable | Raw payload + `received_at` + `processed_at` + outcome per event (90 days); `subscriptions.rc_state_at`; `comp_reason` required plus `comp_granted` / `comp_revoked` audit log with operator identity; structured security events `webhook_auth_failed` (rate-limited log, alert on > 20/5 min) | V16.3 (security events), V16.4 | Integration: comp CLI writes reason and audit line; alert rule present |
| T10 | **Tampering** | A compromised API pool grants itself `pro` | Unchanged P0-11 policies: `cc_app` can insert only `trial` rows; only `cc_webhook` writes `pro` and only for the context user; the webhook pool's DSN is a separate secret; the sync write runs on cc_webhook with `app.current_user_id` = verified principal | V8.2, V15.2 (least privilege) | Existing privilege tests + new: `cc_app` insert of `pro` fails; `cc_webhook` cannot touch `trial`/`comp` |
| T11 | **Spoofing (environment)** | Sandbox purchases grant free `pro` in production | Accepted environments per deployment; production accepts `SANDBOX` only because App Review needs it; sandbox rows flagged and alerted (> 5 active); store sandbox renewals are accelerated, so access is brief; release builds cannot reach the store sandbox outside TestFlight/review | V2.3, V13.1 | Unit: environment filter matrix; alert rule present |
| T12 | **Tampering (client)** | A patched app skips the paywall or fakes `pro` locally | Server enforces `402` on every create and edit (ADR-0011 §3); the app's access state comes from `getMe` / `getSubscription`, never from the SDK's local `CustomerInfo` | V2.3, V8.3 | Existing `402` contract tests; widget test: SDK says active but server says read-only → UI follows the server |

## L3 additions beyond the module defaults

- All RC calls over TLS 1.2+ with system roots, certificate validation never disabled
  (V12.2); `http.Client` with explicit timeouts and no redirects off-host.
- Constant-time comparisons for every secret (V11.2); no custom crypto.
- Security-relevant config validated at boot and fail-closed (V13.1): missing secrets,
  unknown accepted environment, `REVENUECAT_MODE=fake` outside `dev`.
- Business-flow limits documented and tested (V2.1, V2.4): sync budget, transfer alert.

## Launch gates (security, M7-7.3)

- Every row above has its verification green in CI; RLS isolation tests on `subscriptions`;
  log-capture tests; flag ON/OFF contract tests including the webhook's `404`.
- Secrets created in Secret Manager for staging and production; rotation dry-run executed on
  staging (bearer and signing secret) and recorded in the runbook.
- Sandbox matrix (PLAN §8) passed on both stores, including refund and transfer.
- `module_subscriptions` stays OFF in production until this gate is PASS and the owner-gated
  items O1–O8 (PLAN §10) are done.
