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
   DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload load -dir ../legalcorpus/<year>/<version> -dry-run
   ```

3. Ask the CPA to sign off on the source diff, rule-to-article map, activity hints, and all
   user-facing wording. Load the reviewed dataset, then verify every rule reference:

   ```sh
   DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload load -dir ../legalcorpus/<year>/<version>
   DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload verify-refs -version <year.version>
   ```

4. Rerun the legal golden sets and FTS retrieval eval against the candidate corpus. Keep the
   report with the corpus change. CPA labels must be `accepted` before an eval can gate; draft
   labels are reports only. Do not enable `module_legalgrounding` based on draft labels.

   From `backend/`, for each mode (no `-live` uses the deterministic fake; a live model run
   needs the owner's approval, `-live` and `ANTHROPIC_API_KEY`):

   ```sh
   DATABASE_URL=<app-dsn> go run ./cmd/aieval -mode legal-retrieval -fiscal-year <year>
   go run ./cmd/aieval -mode legal-advice -live    # likewise legal-activity, legal-giro
   ```

   Attach each JSON report. A non-zero exit means a live run on accepted labels missed a §8
   threshold.
5. After the CPA approves the diff and the accepted-label eval meets the PLAN §8 thresholds,
   record the signed digest and activate the version:

   ```sh
   DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload approve -version <year.version> -cpa-reference <CPA-reference> -content-digest <CPA-signed-hex-digest>
   DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload activate -version <year.version>
   ```

   Activation retires the previous active version for that fiscal year. Retired versions stay
   available for audit; never reactivate them. A rollback loads the old content under a new
   version, repeats CPA review, and activates that replacement.

Run a rules-reference verification and an eval again after every modification, even if the
annual RMF update already passed. Every shared-environment corpus load or activation is a
release action and needs owner approval.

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
