# MODULE-legalcorpus — Official legal corpus (`module_legalgrounding`)

Status: **Spec (stage 1)** · Owner: architect · Date: 2026-12-18 · MoSCoW: **Must** ·
Depends on: M2 (`module_taxpayers`), M4 (`module_expenses`), M10 (`module_aiassist`)

Sources: [PLAN-ai-legal-grounding.md](PLAN-ai-legal-grounding.md) §§1–9,
[ADR-0017](../adr/0017-legal-grounding-and-taxpayer-activity.md),
[MODULE-aiassist.md](MODULE-aiassist.md) §§2–8, [MODULE-taxpayers.md](MODULE-taxpayers.md) §2.7.

## 1. Scope

Keep immutable, versioned copies of official Mexican tax texts and expose verified passages
as citations for deductibility advice. The module provides the data lifecycle and retrieval
port; `aiassist` remains responsible for classification and the advice use case. No model
generated legal text is returned as a citation. The initial source set is LISR, LIVA, CFF,
RLISR, RLIVA, RCFF and the RMF in force with Anexos 3 and 7. Court rulings, PRODECON,
commercial compilations, SAT *versiones anticipadas*, embeddings and fine-tuning are out of
scope.

## 2. Domain rules

### 2.1 Corpus versions and documents

- A corpus version identifies an immutable set for one fiscal year and one DOF update (for
  example `2027.0`, then `2027.1`).
- A version moves `draft → approved → active → retired`; CPA approval is required before it
  becomes active. Retired versions remain available for audit.
- Each document records its code, official publisher, DOF date, effective date, official URL,
  source SHA-256 and retrieval timestamp. Only official public sources are accepted.
- At most one version is active for each fiscal year. Advice selects the active version for
  `paid_on`'s fiscal year. If none exists, it uses rules-only advice and the reason
  “Fundamento legal pendiente de actualizar”.

### 2.2 Passages and citations

- A passage key is stable within a document (article/fracción/inciso for laws and regulations;
  regla for the RMF), for example `LISR:27:I`.
- Passage text is stored with its normalized search form, ordinal and SHA-256. Full-text
  search uses PostgreSQL's Spanish configuration and a GIN index.
- `PassageSearch` returns a bounded, ranked candidate set. Primary citations come from the
  CPA-reviewed `rule_legal_refs` map; retrieval may add at most two relevant passages.
- A citation is emitted only if its id was in the request's candidate set, resolves in the
  selected corpus version, its stored hash matches, and its document has an official URL.
  Citation fields are rendered from the database, never copied from model output.
- Advice returns at most six citations, each with document, reference, verbatim excerpt (up to
  600 characters), official URL, publication date and origin (`rule` or `retrieved`).

## 3. Ingest and loader lifecycle

The offline `cmd/legalcorpus` loader consumes a reviewable JSONL manifest under
`backend/legalcorpus/<year>/<version>.jsonl`. Ingestion downloads only official sources over
TLS, verifies pinned hashes, splits them into stable passage keys, and writes the manifest for
PR review. Loading is idempotent and rechecks the manifest and content hashes. The loader role
is separate from the app role; the app has SELECT-only access to global reference data.

For each yearly release or DOF modification: ingest, inspect the manifest diff, have the CPA
review changed passages and the rule/article and activity-hint maps, approve and activate the
version. A shared-environment load is a deploy step and requires owner approval. It is data
loading, not a schema migration. Startup checks verify that configured active versions exist;
an absent or incomplete version never silently falls back to stale legal text.

## 4. Retrieval and advice boundary

The adapter implements the domain's `PassageSearch` port with PostgreSQL FTS over the expense
description, catalog category and confirmed activity label. It caps candidates at eight and
uses a statement timeout. The rules catalog supplies primary citation keys; retrieved passages
can only supplement them. Haiku 5.5 receives passages as delimited data and may select only
IDs supplied in that request. The server revalidates every selected ID and renders the
citation from its own database. The model cannot change a rules verdict to a more favorable
one; an activity link of `unrelated` or `unclear`, low confidence, or absent legal basis can
only downgrade to `incierto`.

## 5. Flags and quotas

- `module_legalgrounding` starts OFF and is not included in any preset. It gates legal advice
  citations and the activity link. It requires `module_aiassist`; turning it OFF preserves the
  existing AI advisor behavior.
- `module_activity` starts OFF and is not included in any preset. It gates the SAT activity
  catalog, picker, taxpayer activity field and suggestion operation. Suggestions also require
  `module_aiassist`, current AI consent and remain subject to the shared AI billed-call cap and
  per-minute limit. The catalog and picker work without AI.
- Amendment 2026-12-18 (LG-0 review): suggestions also require module_aiassist, since AI
  consent lives there; the catalog and picker work without AI.
- Corpus/catalog reads are rate-limited. Advice AI calls remain under the shared AI daily
  billed-call cap and per-minute limiter. Activity suggestions count against that same billed
  cap and limiter and have no separate success quota. Rules-only advice incurs no AI quota.

## 6. Data access and privacy

Corpus, legal-document, passage, rule-reference and economic-activity catalog tables contain
public reference data and have no RLS. The application database role is SELECT-only; a
dedicated loader role writes them. Taxpayer activity stays in `taxpayers` under its existing
ENABLE + FORCE RLS and ownership checks. The raw free-text answer to “¿A qué te dedicas?” is
sent to Haiku only after AI consent, held in memory for the request, and never stored or
logged. Only the SAT code and a short user-confirmed label persist. The label is sent only on
that taxpayer owner's consented advice calls.

## 7. Observability

Advice responses include `corpus_version`; the AI usage ledger records corpus and prompt
versions. Versions and manifests are immutable so an answer can be audited later. Emit
structured metrics for retrieval latency, candidate count, active-version availability,
fallback-to-rules-only count, provider latency/cost and citation validation failures. Logs and
traces must not contain giro free text, expense descriptions, labels, or citation content.

## 8. Errors

The API uses the shared RFC 9457-style `ErrorResponse` envelope. Module-off and unavailable
resource conditions are hidden as 404. Input validation uses 400, consent failure 403,
business-rule failure 422, rate or billed-cap exhaustion 429 with `Retry-After`, and provider
unavailability 503. No error echoes user text.

## 9. Test strategy

- Unit tests cover corpus version transitions, stable passage keys, citation hash and candidate
  checks, and the monotonic activity downgrade.
- Loader tests use synthetic fixtures and reviewed source snippets to verify idempotence,
  hashes and article/regla splitting. No external fetch in ordinary tests.
- PostgreSQL integration tests cover FTS, app-role SELECT-only grants, active-version
  uniqueness, and resolution of all curated keys in approved/active versions.
- Contract tests cover citation schemas and the activity endpoints; flag ON/OFF tests prove
  hidden-module 404 behavior. RLS tests prove users cannot read or update another taxpayer's
  activity.
- A CPA-labeled synthetic eval gate runs before enabling the flag and for every corpus update:
  citation validity 100%, curated recall 100%, retrieved precision ≥0.9, activity-link
  accuracy ≥85%, and zero verdict upgrades or output-schema escapes in the injection suite.
- Retrieval p95 target is ≤50 ms; grounded advice p95 ≤5 s; activity suggestion p95 ≤4 s.

## 10. Launch gate

The flag stays OFF until the CPA signs the rule-to-article map, activity hints, user-facing
wording, and corpus version; the legal notice reflects the stored activity code and label; and
the synthetic evaluation meets the targets in PLAN §8. A yearly runbook and reminder cover
RMF and DOF updates.
