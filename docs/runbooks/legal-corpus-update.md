# Runbook: yearly legal corpus update

The legal corpus is immutable and selected by the fiscal year of `paid_on`. Every version
needs a CPA review before approval and activation. Until a year has an active version, grounded
advice falls back to rules-only with the pending-basis reason.

## Annual update

Start when the new RMF and its applicable annexes are published in the DOF, and repeat this
flow for each later DOF modification that changes an in-force source.

1. Pin the official source URLs and SHA-256 values in the reviewed ingestion configuration.
   Exclude SAT advance versions until publication in the DOF.
2. Ingest and inspect the manifest, source snapshots and ordered passage JSONL. Review added,
   changed and removed passage keys against the prior corpus version:

   ```sh
   cd backend
   go run ./cmd/corpusingest -config <reviewed-source-config> -out ../legalcorpus/<year>/<version>
   APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload load -dir ../legalcorpus/<year>/<version> -dry-run
   ```

3. Ask the CPA to sign off on the source diff, rule-to-article map, activity hints, and all
   user-facing wording.

Retrieval and the Advisor read only the **active** version of a fiscal year, and a year with
no active version has nothing to retrieve. An inactive (loaded or approved) version can
therefore never be evaluated. The order below activates in staging first, measures there, and
only then activates in production. Every shared-environment load, approval, activation and
live model run needs the owner's approval first; ask before each step that names staging or
production.

Before the first load in a shared environment, the database must have the `kt_legal_loader`
role, created before the LG migrations ([deploy-gcp §3.2](deploy-gcp.md#3-apply-order-per-environment-staging-first-then-prod)).
In staging and production `corpusload` refuses `load`, `approve`, `activate` and `retire`
without `-confirm-production`, and it prints the target host and database first: check that
line before going on. The read-only `load -dry-run` and `verify-refs` need no flag.

4. **Staging: load, verify and approve.** With the owner's approval, load the reviewed dataset
   into staging, verify every rule reference, and record the CPA-signed digest:

   ```sh
   APP_ENV=staging DATABASE_URL_OWNER=<staging-owner-dsn> go run ./cmd/corpusload load -dir ../legalcorpus/<year>/<version> -confirm-production
   APP_ENV=staging DATABASE_URL_OWNER=<staging-owner-dsn> go run ./cmd/corpusload verify-refs -version <year.version>
   APP_ENV=staging DATABASE_URL_OWNER=<staging-owner-dsn> go run ./cmd/corpusload approve -version <year.version> -cpa-reference <CPA-reference> -content-digest <CPA-signed-hex-digest> -confirm-production
   ```

5. **Staging: activate.** With the owner's approval, activate the version in staging. This
   retires staging's previous active version for that year:

   ```sh
   APP_ENV=staging DATABASE_URL_OWNER=<staging-owner-dsn> go run ./cmd/corpusload activate -version <year.version> -confirm-production
   ```

6. **Staging: evaluate the active version.** From `backend/`, run the retrieval eval against
   staging (the `kt_app` runtime role is enough). It measures what staging now serves:

   ```sh
   DATABASE_URL=<staging-app-dsn> go run ./cmd/aieval -mode legal-retrieval -fiscal-year <year>
   ```

   Model modes need no database: without `-live` they run the deterministic fake. A live model
   run needs the owner's approval, `-live` and `ANTHROPIC_API_KEY`:

   ```sh
   go run ./cmd/aieval -mode legal-advice -live    # likewise legal-activity, legal-giro
   ```

   These model modes are a **classifier-level surrogate** (report `"level": "classifier"`):
   they gate only category accuracy, activity-link accuracy and giro top-1/top-3. The §8
   end-to-end targets (AI-path verdict, rules-only verdict, curated-citation recall,
   retrieved-citation precision) appear as `not_measured_at_classifier_level` and never gate
   here; LG-4.1b measures them through the real Advisor against a seeded staging database.

   Attach each JSON report to the corpus change. CPA labels must be `accepted` (with
   `labelled_by`) before an eval can gate; draft labels are reports only. A non-zero exit means
   a live run on accepted labels missed a gating threshold. Do not enable
   `module_legalgrounding` on draft labels or on the classifier level alone.

   If staging misses a threshold, stop. Roll staging back by loading the previous content
   under a new version, repeating CPA review, and activating that replacement there.

7. **Production: load, approve and activate.** Only after staging passes, and with the owner's
   approval, repeat the load, `verify-refs`, `approve` (same CPA reference and digest) and
   `activate` against production with `APP_ENV=production`, `<production-owner-dsn>` and
   `-confirm-production` on each write. Activation retires
   production's previous active version for that year; retired versions stay available for
   audit and are never reactivated. A production rollback loads the old content under a new
   version, repeats CPA review, and activates that replacement.

Run a rules-reference verification and the staging eval again after every modification, even if
the annual RMF update already passed, before the change reaches production.

## Yearly reminder

Create a recurring annual calendar event for the corpus owner in the last week of December,
with a reminder to check the DOF publication and start this runbook. If the team does not use
a shared calendar, create an issue from the yearly corpus-update template at that time. This
uses existing calendar or issue tracking; it adds no scheduled service.

## Metrics

- **Citations per advice:** chart `citation_count` from structured `ai_legal_advice_completed`
  logs by `corpus_version` and `source`. Investigate a sudden drop or zero citations on
  in-scope answers.
- **No-basis rate:** chart the fraction of those events with `has_legal_basis=false`, grouped
  by corpus version. The log contains aggregate metadata only, never user text or labels.
- **Retrieval recall:** compare FTS top-eight passage keys with each case's expected keys in the
  synthetic retrieval set. Record recall@8 by corpus version and investigate any score below
  0.85; that is the ADR-0017 B2 review trigger.
- **Usage and cost:** use `ai_usage` for `model`, `prompt_version`, `corpus_version`, token
  counts, `cost_micro_usd`, outcome and creation time. Group by corpus version and prompt
  version when reviewing the release report.

Do not add descriptions, stored activity labels, passage text, or taxpayer identifiers to a
metrics query or dashboard.
