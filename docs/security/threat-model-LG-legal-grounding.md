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
| **Tampering** | Prompt injection in giro text, expense description, stored activity label, or corpus passage asks the model to ignore instructions or call everything deductible. | Treat all four sources as untrusted and delimit them in prompts. The stored 80-character label is a persistent injection channel and is explicitly covered by LG-4.2. The model has no tools; output is schema-bound to catalog codes and candidate passage IDs. Verdicts come from deterministic rules; AI can only downgrade. The ≥100-case injection suite has ≥20 cases per input class and requires zero verdict upgrades, zero schema escapes, and zero citations outside the candidate set. |
| **Tampering** | A compromised download, altered mirror, hidden PDF text, or hostile URL poisons the legal corpus or presents a non-official link as official. | Official sources only over TLS; loader allow-lists the exact hosts `sat.gob.mx`, `www.sat.gob.mx`, `omawww.sat.gob.mx`, `dof.gob.mx`, `www.dof.gob.mx`, `diputados.gob.mx` and `www.diputados.gob.mx`, and rejects redirects outside the list. Pinned hashes are reviewed in a PR and yearly/DOF diff by CPA. Passage text is delimited; displayed citation text comes from our database. Loader is idempotent and checks document and passage hashes. |
| **Repudiation** | An advice result cannot be tied to the legal or prompt version used. | Immutable corpus versions; advice response carries `corpus_version`; AI usage ledger records corpus and prompt versions. Keep the source hashes, publication dates and retrieval metadata with each version. |
| **Information disclosure** | Giro free text contains sensitive information about health, religion or third parties. | Never store or log raw giro text. Send it to Haiku only after explicit AI consent and keep it in memory for that request. Request ZDR under ADR-0015. A log-capture test must prove the text is absent from logs and traces. Persist only a SAT code and short user-confirmed label. |
| **Information disclosure** | The suggestion idempotency ledger retains the raw giro request or suggestion response. | LG-2.4 must store only the idempotency key hash plus response metadata needed for replay/audit; never store the request body or raw giro text. The current AI idempotency ledger stores the key hash and claim metadata only, with no request or response body. Add a storage-level assertion to the LG-2.4 tests. |
| **Information disclosure** | A confirmed activity label is disclosed in another taxpayer's advice prompt. | Label is scoped to the taxpayer owner by ownership checks and RLS, and sent only on that owner's consented advice request. It is never logged. |
| **Denial of service / Elevation of cost (M1)** | Throwaway trial accounts use the pre-onboarding suggestion endpoint to exhaust the shared global AI cap and deny scans/advice to other users. | Require verified email and AI consent. Suggestions have a small independent per-user budget (initially 5 successful suggestions/day), separate from scan and advice budgets, plus a per-IP rate limit. Keep the shared global cap and alert on its consumption by accounts without a taxpayer. Bound the input and FTS candidates; return 429 with `Retry-After`. |
| **Tampering / validation (L2)** | Model returns a malicious, malformed, overlong, or invented activity suggestion label/code. | Server sanitizes labels using trim, NFC, invisible-character rejection and an 80-code-point limit. Validate each code against the current SAT catalog and discard unknown codes before returning suggestions. |
| **Tampering / validation (L3)** | Invisible Unicode controls hide prompt instructions or bypass label/description length validation. | Tests cover Cc/Cf controls (including U+200B, U+200D, U+202E, U+2066, U+00AD, U+FEFF), U+2028/U+2029, whitespace-only values, and code-point length after trim plus NFC. Apply one shared validator to label and description. |
| **Repudiation / provenance (L4)** | A client falsifies whether a stored activity came from manual selection, AI, or a CSF import. | `source` is server-set and never accepted from the client. Derive `manual` from picker/manual write, `csf` from the trusted CSF import path, and `ai` only when the selected code matches a recent suggestion issued to the same user; retain no raw suggestion text for provenance. |
| **Information disclosure / over-trust** | A user interprets a citation or activity match as individualized legal advice. | Keep NG1 visible; show verbatim source text and an official link; allow `incierto`; use CPA-reviewed templates including “Valídalo con tu contador”. No model-generated prose is shown. |

## Launch gates

- CPA approves the rule-to-article map, activity hints, all user-facing wording and each active
  corpus version before the flag is enabled.
- Contract, flag ON/OFF, RLS isolation, loader hash/idempotency (including no request-body persistence), and log-capture tests pass.
- The synthetic eval reaches 100% citation validity, ≥0.9 retrieved-citation precision, ≥85%
  activity-link accuracy, and zero verdict upgrades or schema escapes under injection.
- `module_legalgrounding` remains OFF until the launch gates and privacy-notice update are
  complete.
