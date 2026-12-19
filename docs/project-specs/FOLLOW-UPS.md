# Follow-ups register

Cross-module follow-ups that outlive the PR that raised them. The per-module tables in
[PLAN-control-contable.md](PLAN-control-contable.md) stay the source of record for module tasks.
This file collects open cross-module work, its blockers and its owner; closed rows are removed.

Verified against `story/FU2-keyrotation-hardening` at `b229f7a` (2026-12-09).

**Status values**

- `open-unblocked`: an agent can start now.
- `blocked-on-owner`: waits on an owner decision, account, person or manual pass (PLAN §6, `OB*`).
- `blocked-on-env`: waits on something that has to happen in each environment first.
- `accepted-risk`: security accepted it; act only when the stated trigger happens.

**Upkeep.** When a PR closes an item, delete its row in that PR and cite the PR in the commit
body. An item added here names its origin PR. Stale rows are bugs.

## Auth and email (M1)

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Real email provider adapter (M1-06, OB2). The outbox is done ([#177](https://github.com/romodevx/control-contable/pull/177)), so this is only the provider and its secret. `module_auth` cannot be ON in a shared environment without it | PLAN M1-06 | blocked-on-owner | backend-sr |
| Outbox delivery: the run timeout equals the interval (`DeliveryRunTimeout = DeliveryInterval`, `backend/internal/auth/usecase/delivery.go`), so a slow provider cuts a batch of 20 and each unsent row loses an attempt to the 2-minute lease. Add a per-send timeout and size the batch to `RunTimeout / sendTimeout`, or stop counting attempts that never reached the provider. Do it with M1-06 | [#177](https://github.com/romodevx/control-contable/pull/177) security note 1 | blocked-on-owner (lands with OB2) | backend-sr |
| Social login (Google, Apple, Facebook) after the MVP. The MVP keeps email and password only (owner decision, 2026-12-09; out of scope in [MODULE-auth](MODULE-auth.md)). Needs an ADR first: a `user_identities` table (provider, provider subject, RLS) instead of new `users` columns, `users.password_hash` made nullable with the PHC check kept for non-null values (expand/contract), ID-token verification on the backend (issuer, audience, nonce), account linking only to a verified email, and Sign in with Apple on iOS whenever another social provider ships (App Store guideline 4.8). Owner supplies the Google Cloud OAuth clients, the Apple Services ID and key (OB7 account), and the Meta app | Owner request 2026-12-09 | blocked-on-owner | architect + security + backend-sr |
| Real legal documents (terms, aviso de privacidad) replace the `.invalid` placeholders; consents re-affirmed at verify (OB10) | PLAN M1 follow-ups (#34, #40) | blocked-on-owner | backend-sr + owner (lawyer) |

Dropped: #177 security note 2 (outbox key rotation drops in-flight rows). Done in
[#180](https://github.com/romodevx/control-contable/pull/180): `AUTH_OUTBOX_PREVIOUS_KEY` slot and
the drain step in [runbooks/key-rotation.md](../runbooks/key-rotation.md).

## Redesign Cobalto (RD)

Deferred artboard items from [PLAN-redesign-cobalto.md](PLAN-redesign-cobalto.md) §7; see
[ADR-0018](../adr/0018-cobalto-design-direction.md). These are outside the Cobalto redesign
scope.

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Change password | PLAN RD §7, Perfil | deferred | backend-sr |
| Sessions and devices management | PLAN RD §7, Perfil | deferred | backend-sr |
| Export personal data | PLAN RD §7, Perfil | deferred | backend-sr |
| Forgot password flow | PLAN RD §7, Login / MODULE-auth | deferred | backend-sr |
| Planes screen for pending subscriptions (M7 owner-blocked) | PLAN RD §7, Planes | deferred | frontend-sr |
| AI on/off switch in Ajustes (requires consent-withdrawal endpoint) | PLAN RD §7, Ajustes | deferred | backend-sr |
| Email reminders and 1/3/7 days-before settings | PLAN RD §7, Recordatorios | deferred | backend-sr |
| Scan capture in deductions and salary statements | PLAN RD §7, NuevaDeduccion / ConstanciasSueldo | deferred | flutter |
| Run the Cobalto goldens in CI (macOS job, or Linux-rendered goldens); today Linux CI skips them and only local macOS runs gate them | RD-0 code review, ADR-0018 implementation notes | open | devops-sr |

## Subscriptions (M7)

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Pricing (OB1), RevenueCat account (OB8), Apple Developer and Google Play accounts (OB7). Per-scheme auth ([#176](https://github.com/romodevx/control-contable/pull/176)) and access on `GET /v1/me` are done; M7-04 live check, M7-08, M7-10 and M7-12 wait on these | PLAN M7, §6 | blocked-on-owner | devops-sr (store config), backend-sr, frontend-sr |

## Reminders and push (M9)

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| `devices_claim_*` policies (`backend/migrations/20261021101000_reminders.sql`) are `TO cc_auth_definer` and widen on `app.device_claim_id` / `app.device_claim_hmac`, which any caller can set for its session before calling another `cc_auth_definer` function. Same pattern FU2-2 removed from the re-seal: give `claim_push_token` its own definer role (or prove every other `cc_auth_definer` function filters `devices` explicitly) and add a cross-user test with the settings pre-set. Not exploitable today: `claim_push_token` is the only `cc_auth_definer` function that touches `devices` and it overwrites both settings first (FU2 security gate, LOW latent); at minimum add a catalog test that fails if another `cc_auth_definer` function references `devices` | FU2-2 db-sr note ([#204](https://github.com/romodevx/control-contable/pull/204)) | open-unblocked | security + db-sr |
| Firebase project with the APNs key (OB9): live push walk on Android and iOS ([runbook §8](../runbooks/reminders.md#8-first-live-push-check)) before `module_reminders` is ON in a shared environment | PLAN M9 (OB9 live) | blocked-on-owner | qa-sr + owner |

## Tax engine, withholdings and annual (CPA)

All items below are in [CPA-REVIEW.md](../reviews/CPA-REVIEW.md) and wait on the CPA (OB5).

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| M5-33: CPA sign-off of the monthly golden suite; un-skip ⚠️ cases or record decisions | PLAN M5-33 | blocked-on-owner | qa-sr |
| WH-17: CPA review of the withholding rules (A1–A4, A6–A8, A10) and withheld-IVA timing (OQ-W4); each answer bumps `WithholdingTableVersion`, then a backfill run | PLAN WH-17 | blocked-on-owner | qa-sr |
| ANN-27: CPA sign-off of the annual goldens; un-skip AN-04 / AN-07 PTU | PLAN ANN-27 | blocked-on-owner | qa-sr |
| OQ-R1: Friday extension (CFF art. 12 ¶5). Today the earlier Friday is kept and dates are "sujetas a confirmación" | PLAN M9, MODULE-reminders OQ-R1 | blocked-on-owner | qa-sr + pm |
| Monthly half-centavo items: ISR as shown (rounded before credits) and the 601 "base × 30 %" display centavo | [#156](https://github.com/romodevx/control-contable/pull/156) | blocked-on-owner | qa-sr |

## Data and migrations

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Drop legacy `incomes.counterparty_type` in its own migration. Ledger reads already moved to `counterparty_kind` ([#178](https://github.com/romodevx/control-contable/pull/178)); writes still mirror the column (`20261018100000_withholdings_backfill_worker.sql` grants it). Needs the WH-08 backfill applied in every environment first ([runbook](../runbooks/withholdings-backfill.md)) | PLAN WH-08 contract step | blocked-on-env | db-sr + backend-sr |
| Create the NOLOGIN `cc_worker_definer` role once per environment before the backfill and key re-seal migrations ([runbook §0](../runbooks/withholdings-backfill.md#0-once-per-environment-the-cc_worker_definer-role)), and `cc_reseal_definer` before `20261209100000_key_reseal_definer_role.sql` ([key-rotation runbook §0](../runbooks/key-rotation.md#0-prerequisites)) | WH-08, [#180](https://github.com/romodevx/control-contable/pull/180), FU2-2 | blocked-on-env | devops-sr + db-sr |

## Key rotation (WP3, ADR-0012)

From the [#180](https://github.com/romodevx/control-contable/pull/180) security and tech-lead review
(non-blocking). ADR-0012 was accepted with amendments in FU2 (FU2-1); notes 1 and 4
(re-seal definer role, `updated_at`) are done in FU2-2, and notes 2 and 3 (cursor and key
distinctness) are done in FU2-3.

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Implement [ADR-0013](../adr/0013-pepper-rotation.md) pepper rotation once Accepted: phase 0 enablement (write-version table, dual-version lookups, array-bound auth scope, re-hash targets in the `keyrotation` job, separate rate-limit secret) and a pepper section in the key rotation runbook | [#205](https://github.com/romodevx/control-contable/pull/205) (ADR-0013) | open-unblocked | backend-sr + db-sr |

## Mobile and accessibility

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Manual TalkBack pass (real Android device) and VoiceOver (iOS) for the dashboard, history and annual screens | PLAN M6 FU6, M8 QA §5, ANN QA §7 (OB6) | blocked-on-owner | qa-sr + owner |

## Release infrastructure (REL)

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Replace `sslmode=verify-ca` with the Cloud SQL Go connector (`cloud.google.com/go/cloudsqlconn`, `WithPrivateIP()`, pgx v5 dialer in `internal/platform/pgdb`). It gives mTLS with ephemeral client certificates, verifies the server against the instance CA without a mounted file, and checks IAM per connection. Then grant `roles/cloudsql.client` to the api, worker and migrate SAs (project-level; there is no instance-level IAM), set `ssl_mode = "TRUSTED_CLIENT_CERTIFICATE_REQUIRED"` in `infra/gcp/modules/database`, drop the `db-server-ca` secret and volume, and consider IAM database authentication (`cloudsql.iam_authentication=on`) so the runtime roles need no password. New Go dependency: needs an ADR addendum to ADR-0001 and govulncheck | REL-09 infra gate F3 (minimum fix shipped: verify-ca + startup guard) | open-unblocked | backend-sr + devops-sr + security |
| Binary Authorization on the prod project (attestor from the GitHub build-provenance attestations), so Cloud Run itself refuses unattested images, not only the deploy workflow | REL-09 infra gate F6 (long-term option) | open-unblocked | devops-sr + security |
| Container vulnerability scan with evidence: enable `containerscanning.googleapis.com` on the staging registry, or Trivy/Grype in the build job | REL-09 infra gate I5 | open-unblocked | devops-sr |
| Cloud SQL server CA rotation: store the current and the upcoming CA in the `db-server-ca` secret before rotating, because the app reads it once at startup and connections fail between rotation and redeploy | REL-09 re-review N2 | open-unblocked | devops-sr |
| The TLS startup guard reads the first `sslmode` of a keyword/value DSN while pgx uses the last; validate with `pgconn.ParseConfig` instead | REL-09 re-review N3 | open-unblocked | backend-sr |
| Narrow the prod deployer's Artifact Registry writer role on the staging repo to a custom role that can only create tags and read images | REL-09 re-review N1 | open-unblocked | devops-sr + security |
| Before the first production deploy: container scan evidence (I5 above) is a gate | REL-09 re-review | open-unblocked | devops-sr |
| REL-1 code-gate minors, fix before the first production deploy: worker pool `instance_splits` in `ignore_changes`; probe/timeout/migrate sizing literals into variables; prod `disk_size_gb` parity; Docker build cache not exported to GHA; deploy plan diffs only `HEAD^1..HEAD` (a quick docs commit after a backend change skips the deploy); a failed attestation makes a re-run refuse the digest forever; a waiting prod approval blocks another dispatch; tag cleanup errors when `gcloud run deploy` itself failed; runbook gaps (run from repo root, `go` prerequisite, `host.docker.internal` on Linux, broken "3.4" reference, repository-id tfvars needed at §3.1, first prod deploy needs the first dev→main release); `cmd/flags` has no TLS guard | REL-1 code-reviewer gate | open-unblocked | devops-sr |

## Repository hygiene

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Close the open GitGuardian alerts in the GitGuardian dashboard (test secrets are now generated at runtime) | Coordinator note | blocked-on-owner | security + owner |

## Accepted risks

Recorded so nobody re-opens them by accident. Act only on the trigger.

| Risk | Origin | Trigger to act | Owner agent |
|---|---|---|---|
| Reminders definers reuse shared owners instead of a dedicated `cc_device_definer`: `claim_push_token` is owned by `cc_auth_definer`, `due_reminder_users` (feeds the `notification_log` exactly-once run) by `cc_worker_definer` (`20261021101000_reminders.sql`) | [#170](https://github.com/romodevx/control-contable/pull/170) security gate, pinned by `TestReminderFunctions_DefinerReach` | A second definer that reads or writes `devices`, or dynamic SQL in any `cc_auth_definer` function | db-sr + security |
| Flag cache-miss timing: a disabled route reads the DB once per TTL, a nonexistent one never does (tiny oracle) | [#19](https://github.com/romodevx/control-contable/pull/19) review FU1 | Flags become user-sensitive, or a pre-warm/background refresh is added for another reason | backend-sr |
