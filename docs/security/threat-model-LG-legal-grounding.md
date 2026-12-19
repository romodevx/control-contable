# Threat model — LG legal grounding and taxpayer activity

Status: **Design review** · Date: 2026-12-18 · Scope: LG-0.1 / ADR-0017

## System and trust boundaries

The feature adds a versioned public legal-text corpus and SAT economic-activity catalog in
PostgreSQL, a dedicated offline corpus loader, an activity-suggestion call to Haiku 5.5, and
grounded deductibility advice. The user's raw giro text and expense description cross the
application-to-provider boundary only after AI consent. Taxpayer activity code and confirmed
label are stored under taxpayer RLS. Public corpus/catalog data is writable only by the loader
role and readable by the app role. Legal text returned to users is rendered from the database.

Assets: taxpayer data and privacy, advice integrity, immutable legal versions and hashes,
provider quota/cost, and audit metadata. Actors: authenticated taxpayer, malicious user,
compromised source or mirror, compromised provider response, and privileged loader operator.

## STRIDE analysis

| STRIDE | Threat | Mitigations and verification |
|---|---|---|
| **Spoofing** | A caller supplies or guesses another user's taxpayer ID and activity. | ADR-0011 ownership checks and taxpayer ENABLE + FORCE RLS. Add isolation tests proving user A cannot read or update user B's activity; denied ownership is indistinguishable 404. |
| **Tampering** | Prompt injection in giro text or expense description asks the model to ignore instructions or call everything deductible. | The model has no tools. User text is data in the user turn, never part of the system prompt. Structured output is limited to catalog codes, candidate passage IDs, confidence and a bounded label. User confirms the label. Verdicts come from deterministic rules; AI can only downgrade. LG-4.2 injection suite must show zero verdict upgrades and zero schema escapes. |
| **Tampering** | A compromised download, altered mirror, or hidden PDF text poisons the legal corpus. | Official sources only over TLS; pinned hashes in a manifest reviewed in a PR; yearly/DOF diff reviewed by CPA. Passage text is sent as delimited data. Displayed citation text comes from our database, never model output. Loader is idempotent and checks document and passage hashes. |
| **Repudiation** | An advice result cannot be tied to the legal or prompt version used. | Immutable corpus versions; advice response carries `corpus_version`; AI usage ledger records corpus and prompt versions. Keep the source hashes, publication dates and retrieval metadata with each version. |
| **Information disclosure** | Giro free text contains sensitive information about health, religion or third parties. | Never store or log raw giro text. Send it to Haiku only after explicit AI consent and keep it in memory for that request. Request ZDR under ADR-0015. A log-capture test must prove the text is absent from logs and traces. Persist only a SAT code and short user-confirmed label. |
| **Information disclosure** | The suggestion idempotency ledger retains the raw giro request or suggestion response. | LG-2.4 must store only the idempotency key hash plus response metadata needed for replay/audit; never store the request body or raw giro text. The current AI idempotency ledger stores the key hash and claim metadata only, with no request or response body. Add a storage-level assertion to the LG-2.4 tests. |
| **Information disclosure** | A confirmed activity label is disclosed in another taxpayer's advice prompt. | Label is scoped to the taxpayer owner by ownership checks and RLS, and sent only on that owner's consented advice request. It is never logged. |
| **Denial of service / Elevation of cost** | Repeated suggestions or broad FTS queries consume provider budget or database resources. | Shared daily billed-call cap and per-minute limits, 300-character suggestion bound, catalog query bound, capped FTS candidates and statement timeout. Return 429 with `Retry-After`; activity suggestions have no separate success quota. |
| **Information disclosure / over-trust** | A user interprets a citation or activity match as individualized legal advice. | Keep NG1 visible; show verbatim source text and an official link; allow `incierto`; use CPA-reviewed templates including “Valídalo con tu contador”. No model-generated prose is shown. |

## Launch gates

- CPA approves the rule-to-article map, activity hints, all user-facing wording and each active
  corpus version before the flag is enabled.
- Contract, flag ON/OFF, RLS isolation, loader hash/idempotency (including no request-body persistence), and log-capture tests pass.
- The synthetic eval reaches 100% citation validity, ≥0.9 retrieved-citation precision, ≥85%
  activity-link accuracy, and zero verdict upgrades or schema escapes under injection.
- `module_legalgrounding` remains OFF until the launch gates and privacy-notice update are
  complete.
