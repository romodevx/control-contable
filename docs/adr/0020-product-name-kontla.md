# ADR-0020 — Product name: Kontla

| Field | Value |
|---|---|
| Status | **Accepted** (2026-12-22, owner decision) |
| Date | 2026-12-22 |
| Related | [ADR-0001](0001-stack.md), [ADR-0018](0018-cobalto-design-direction.md), [docs/api/CONTRACT.md](../api/CONTRACT.md) |
| Owner | architect |

## Context

The product shipped under the working name "Control Contable". The `controlcontable.mx` and
`controlcontable.com` domains are taken, and the owner wanted a short, memorable, Mexican
name. On 2026-12-22 the owner chose **Kontla** (first proposed as "Cuentla", then changed
to the K spelling the same day). The name joins "konta" (*contar*, *contabilidad*) to the
Nahuatl place suffix *-tla(n)*, as in Mazatlán or Tlaxcala, so it reads as "the place where
the accounts are kept". A future AI assistant will use the diminutive **Kontlita**. On
2026-12-22 `kontla.com`, `kontla.mx`, `kontla.com.mx` and `kontla.app` were unregistered.
The IMPI trademark search is still pending.

No app is published to a store yet and no cloud environment exists, so identifiers that
cannot change after launch (bundle and application ids, Terraform state prefixes, the
database name) can still change now at no cost.

## Decision

Rename every user-facing name and every identifier that is still free to change:

| What | Before | After |
|---|---|---|
| Display name (app, l10n, docs, OpenAPI `info.title`) | Control Contable | Kontla |
| iOS bundle id / Android application id | `mx.romodevx.controlContable` / `mx.romodevx.control_contable` | `mx.kontla.app` (+ `.dev`, `.staging`) |
| Android namespace and Kotlin package | `mx.romodevx.control_contable` | `mx.kontla.app` |
| Dart package | `control_contable` | `kontla` |
| Go module | `github.com/romodevx/control-contable/backend` | `github.com/romodevx/kontla/backend` |
| Reminder deep link scheme | `controlcontable://` | `kontla://` |
| Database name (Cloud SQL, local compose, test template) | `control_contable` | `kontla` |
| Terraform `app` label, Artifact Registry repo, state prefixes | `control-contable` | `kontla` |
| Local compose project, container and volume | `control-contable-*` | `kontla-*` |

These identifiers stay as they are on purpose. They are protocol or cryptographic constants
that no user sees, and changing them would only add risk:

- HMAC and derivation labels: `control-contable/rate-limit-key/v1`,
  `control-contable/revenuecat-read-budget/v1`, `control-contable/subscriptions/user-hash/v1`,
  the dev user-hash label and the reminders collapse-id label. A new label would silently
  change every derived value.
- The bearer challenge `Bearer realm="control-contable"`. It is a frozen contract node
  (`WWWAuthenticate`, CONTRACT.md).
- The access-token issuer and audience (`control-contable`, `control-contable-api`).
- Applied migrations, including the `control-contable.invalid` legal-document seed URLs.
  Migrations are immutable.
- The `cc_` prefix of database roles, the `CC_` prefix of environment variables and the
  `cc-*` Terraform `name_prefix` of cloud resources.
- Historical records: `docs/reviews/`, `.gstack/qa-reports/`, the CHANGELOG history, and the file name
  `PLAN-control-contable.md`, which many documents link to (renamed by the Amendment).
- The common-password blocklist keeps the old service name and adds the new one.

## Consequences

- The GitHub repository was still `romodevx/control-contable` until the owner renamed it (see the Amendment).
  GitHub redirects the old URL, and the Go module path does not need to resolve for a main module.
- A local database created before this change sits in the old `control-contable-pgdata`
  volume. The renamed compose project starts with a new, empty `kontla-pgdata` volume, and
  `make migrate` rebuilds it. The old volume is not deleted.
- The bundle and application id `mx.kontla.app` is the reverse DNS of `kontla.app`. Buy that
  domain before the first store submission, or accept the risk that someone else registers it.
- Links to past pull requests and files kept the `romodevx/control-contable` host, because
  that was the repository's name then; the Amendment rewrote them to `romodevx/kontla`, and
  GitHub redirects the old ones.
- The Firebase, RevenueCat and store records are created with the new ids when the owner
  sets them up, so they need no migration.
- If the IMPI search finds a conflict, the same table is the checklist for another rename.

## Amendment (2026-12-23, before launch)

The owner asked for Kontla across the whole project, and nothing is deployed yet, so the
constants listed above as kept on purpose change now, while it costs nothing:

- The GitHub repository is `romodevx/kontla`. GitHub redirects the old URLs.
- HMAC and derivation labels: `kontla/rate-limit-key/v1`, `kontla/revenuecat-read-budget/v1`,
  `kontla/subscriptions/user-hash/v1`, `kontla-dev-subscriptions-user-hash-v1` and
  `kontla reminders collapse id v1`. Only local development values change: rate-limit buckets
  restart and local user hashes differ. No production value exists yet.
- The bearer challenge is `Bearer realm="kontla"` (OpenAPI `WWWAuthenticate` const and
  CONTRACT.md updated). No client parses it.
- The access-token issuer and audience are `kontla` and `kontla-api`. Local sessions issued
  before the change are refused once, and the app signs in again.
- The plan file is `PLAN-kontla.md`, and every link to it was updated.

Still kept: applied migrations (immutable, including the `control-contable.invalid`
placeholder URLs, which the real legal URLs replace before launch); the `cc_`/`CC_`/`cc-`
technical prefixes of database roles, environment variables and cloud resources; and the
historical records. After launch, a label or token claim changes only with a new version and
a migration plan.

## Amendment 2 (2026-12-23, before launch)

The owner extended the rename to everything still kept above, since nothing is deployed:

- Migrations are edited in place: the legal-document seed URLs use `kontla.invalid` and the
  purge migration links `PLAN-kontla.md`. A local database created before this change must be
  recreated (`make db-reset`); shared environments do not exist yet.
- The technical prefix is `kt`: database roles `kt_*` (`kt_owner`, `kt_app`, `kt_webhook`,
  `kt_worker` and the definer/admin roles), environment variables `KT_*` in
  `infra/local/.env`, store product IDs `kt_pro_weekly|monthly|yearly`, and the Terraform
  `name_prefix` `kt-<env>` for cloud resources and secrets.
- Historical records (past reviews, QA reports and CHANGELOG entries) keep the old names.
