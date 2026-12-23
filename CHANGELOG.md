# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Landing page (LP-1): static Kontla page in `landing/` for Firebase Hosting, built from the owner's
  design canvas and logo (Cobalto palette plus coral and crema, light and dark mode, an interactive
  IVA/ISR teaching demo), with static checks in `scripts/landing_test.sh` and the `landing` CI workflow.
- Subscriptions QA and docs (M7-7.1, M7-7.2, M7-7.4): a lifecycle E2E of the real API wiring, the
  worker's reconcile job and the dev RevenueCat fake (purchase, renewal, cancel, refund, refund with
  no webhook, grace, billing retry, transfer, alias merge, duplicate and out-of-order webhooks,
  RevenueCat down, a `429` storm, flag ON/OFF, the `demo_monetization` preset); k6 scripts for the
  webhook, `getSubscription` and `syncSubscription` against the fake (local only) with their seed
  script; the module page `docs/modules/subscriptions.md`; runbook sections for secret rotation,
  RevenueCat outage, alias conflict, re-enable, backlog and sweep lag, capacity, and comp through an
  IAM login; the c4 sequence for the REST v2 read outside the transaction; the `cc_webhook` role
  grants in the data model.
- `GET /v1/subscription` (`getSubscription`): the caller's access and plan, 600 reads per hour
  per user, behind `module_subscriptions` (M7-4.1).
- `POST /v1/subscription/sync` (`syncSubscription`): the app's RevenueCat pull after a purchase
  or restore. It requires `Idempotency-Key` (the same key within 24 h replays without a read, and
  concurrent requests with one key in one instance make one read), allows 30 per hour per user, answers 503 when
  RevenueCat is unreachable and 400 for any request body (M7-4.2).
- `cmd/comp`: the operator CLI that grants, revokes and lists comped `pro`. It runs as the
  operator's own login under `cc_comp_admin`, dry run by default, and takes its environment from
  the database's one-row `deployment_marker` table (M7-4.3; runbook `docs/runbooks/subscriptions.md`).
- Subscriptions log metrics and alert policies (`infra/gcp/modules/app/monitoring_subscriptions.tf`),
  including a reconcile-worker absence alert and a sync-share exhaustion alert (M7-4.5).
- The router's `BodylessOperations` option: listed operations refuse any request body with 400.

### Changed

- The repository is `romodevx/kontla`, and the remaining technical names follow it before launch
  (ADR-0020 amendment): HMAC/derivation labels `kontla/…`, bearer challenge
  `Bearer realm="kontla"` (OpenAPI const), access-token issuer/audience `kontla`/`kontla-api`,
  and `PLAN-kontla.md`. Local sessions sign in again; local rate-limit buckets restart.
- Technical prefix `kt` before launch (KP, ADR-0020 Amendment 2): database roles `kt_*`,
  environment variables `KT_*`, store product IDs `kt_pro_*` (contract 0.24.0, examples only),
  Terraform `name_prefix` `kt-<env>`, and `kontla.invalid` seed URLs in the migrations, edited in
  place. Rename the keys in `infra/local/.env` and recreate the local database (`make db-reset`).
- Kontla logo from the brand kit's route 01 Pliegue (LK; masters in `docs/design/kit/01-Pliegue/`):
  the Cobalto login shows the K mark (read out as "Kontla") instead of the written name, in the
  kit's white version on dark themes; the boot splash shows the K unfolding face by face and
  folding away in a loop (still under reduced motion); the iOS and Android launcher icons are the
  kit's `Icono.svg`; the landing uses the kit's full logo (white on dark), its symbol as favicon
  and a new share image. The app draws the kit geometry with `KontlaMark` (no new dependency).
- Kontla brand system v1.0 (AB-1): `docs/design/BRAND.md` records the owner's brand identity and
  design system (2026-12-23) as the source of truth. The Cobalto direction takes its tokens with no
  widget, logic or behavior change: light and dark palettes (§05, §06), the mobile type scale (hero
  36, screen title 30, section 22, card title 18, body and buttons 16), 12/12/16 radii, and the
  logo's vermillion as the Capturar ring. Two chart series deviate where the spec's own
  accessibility rule requires it (ISR #9B3A9F, expense series #B83A1F; documented). Every contrast
  pair and chart-series floor passes; goldens regenerated.
- Landing page brand system (LP2-1): the landing follows the Kontla brand system v1.0
  (`docs/design/BRAND.md`, merged with AB-1): its font import, §05/§06 tokens, §08 type scale,
  §11 radii, cobalt primary buttons (vermillion accent only), tabular `$… MXN` amounts.
- The product is now **Kontla** (ADR-0020): app display name, l10n strings, docs and the OpenAPI
  title; bundle and application ids `mx.kontla.app`; Dart package `kontla`; Go module
  `github.com/romodevx/kontla/backend`; deep link scheme `kontla://`; database name, Terraform
  labels and local compose names `kontla`. Cryptographic labels, the frozen bearer realm,
  token issuer and audience, and applied migrations keep the old name on purpose.
- Subscriptions capacity figures corrected: one RevenueCat snapshot is three requests, so the app's
  sync share holds about 32 syncs a minute, the reserved webhook share about 72 pulls a minute and
  the daily sweep about 57,600 users (the earlier 170,000 counted one request per read).
- Account deletion purges the user's subscription data in its own transaction. Inbox rows that
  also name another user are kept with the deleted user's id replaced by the keyed hash, and the
  purge's candidate scan is indexed (M7-4.6, M7-1 F2).
- The entitlement audit source is set by the database trigger, never the caller, and a comp
  reason must have at least three non-blank characters (M7-1 F1).
- `deployment_marker`: one row naming the database's environment, written by `cc_owner` once per
  environment after the migrations (statement in the subscriptions runbook).
