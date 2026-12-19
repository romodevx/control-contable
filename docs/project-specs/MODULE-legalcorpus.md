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
- The version prefix is its four-digit fiscal year. A version moves only one step at a time:
  `draft → approved → active → retired`; CPA approval is required before it becomes active
  and is recorded as `approved_at` plus an `approved_by` CPA reference. Approval and activation
  run as `cc_owner` (an owner-approved deploy step); `cc_legal_loader` has no UPDATE on
  `corpus_versions`, so a load can never approve itself. Readers must filter on
  `status = 'active'` (cc_app can read draft rows). Retired versions
  remain available for audit. Only an empty draft may be deleted.
- Documents and passages may be inserted, updated or deleted only while their version is
  `draft`. The database enforces this for every writer, including the loader. Version identity
  and approval metadata cannot be rewritten after creation/approval.
- Each document records its code, official publisher, DOF date, effective date, official URL,
  source SHA-256 and retrieval timestamp. Only official public sources are accepted.
- At most one version is active for each fiscal year. Advice selects the active version for
  `paid_on`'s fiscal year. If none exists, it uses rules-only advice and the reason
  “Fundamento legal pendiente de actualizar”.

### 2.2 Passages and citations

- A passage key is stable within a document (article/fracción/inciso for laws and regulations;
  regla for the RMF), for example `LISR:27:I`.
- A `rule_legal_refs` row belongs to one `corpus_version_id` and stores the stable `passage_key`,
  not a passage row ID. It resolves against documents and passages in that same version at read
  time. There is no passage foreign key because passage IDs vary by release. Draft loading only
  replaces that draft's refs; approval checks its stored confidence and resolves every stored
  key in the same transaction. An explicit low-confidence approval override is recorded in
  `corpus_versions.approval_note`. `cc_app` reads refs, and only drafts accept loader writes.
- Article-level rule keys (exactly one colon, for example `LISR:25`) resolve when the selected
  version contains either that exact passage or a child passage whose key starts with
  `LISR:25:` (for example `LISR:25:I`). Fraction-level and deeper keys resolve only by exact
  match. Catalog transcriptions retain the original `legal_basis`, low confidence and CPA
  review metadata until LG-4.4 signs off.
- Passage text is stored with its normalized search form, ordinal and SHA-256. The ingest CLI
  (LG-1.2) produces `normalized_text` by lowercasing, folding accents in the style of
  `unaccent`, collapsing each whitespace run to one ASCII space and trimming the result. The
  database stores the CLI output as-is and builds its search vector from it; the golden loader
  test pins this rule. Full-text
  search uses PostgreSQL's Spanish configuration and a GIN index.
- `PassageSearch` returns a bounded, ranked candidate set. Primary citations come from the
  CPA-reviewed `rule_legal_refs` map; retrieval may add at most two relevant passages.
- A citation is emitted only if its id was in the request's candidate set, resolves in the
  selected corpus version, its stored hash matches, and its document has an official URL.
  Citation fields are rendered from the database, never copied from model output.
- Advice returns at most six citations, each with document, reference, verbatim excerpt (up to
  600 characters), official URL, publication date and origin (`rule` or `retrieved`).

## 3. Ingest and loader lifecycle

The offline `cmd/corpusingest` command writes a reviewable dataset directory containing
`manifest.json`, one `<document-code>.source` snapshot, and one `<document-code>.jsonl` file.
`cmd/corpusload load -dir <dataset-dir>` verifies each pinned source hash, re-runs the same
extractor and splitter, and requires every passage field and its order to match exactly. The
loader computes a canonical digest over documents, passages and refs. The CPA signs that
digest; `cmd/corpusload approve -version <year.version> -cpa-reference <reference>
-content-digest <hex>` accepts only the stored digest. `cmd/rulerefs` generates the catalog
seed. The loader role is separate from the app role; the app reads only active global
reference data.

For each yearly release or DOF modification: ingest, inspect the manifest diff, have the CPA
review changed passages and the rule/article and activity-hint maps, approve and activate the
version. A shared-environment load is a deploy step and requires owner approval. It is data
loading, not a schema migration. Startup checks verify that the configured active version
exists; when it does not, the API falls back to rules-only with a logged reason code, never
stale legal text.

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

Corpus tables (`corpus_versions`, `corpus_documents`, `corpus_passages`, and
`rule_legal_refs`) and the economic-activity catalog contain public reference data and have
no `user_id`. They follow the repository's catalog-table convention: ENABLE + FORCE RLS,
explicit SELECT policies for `cc_app`, and write policies only for `cc_legal_loader` (with a
migration-only `cc_owner` policy because FORCE also applies to the owner). `cc_app` is
SELECT-only; the NOLOGIN loader can write corpus tables and has no grants on user tables.
Taxpayer activity stays in `taxpayers` under its existing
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

Tests are written red-first for each acceptance criterion. Unit tests are deterministic and do
not fetch external sources; PostgreSQL integration tests use the real migrations and runtime
roles; contract tests exercise the registered HTTP routes and problem envelope; mobile tests
cover visible behavior. The following test IDs are required before each story is accepted:

| Story | Unit / loader | PostgreSQL integration | Contract / UI / evaluation |
|---|---|---|---|
| LG-1 | `LG1-SPLIT`: reviewed golden passage keys and hashes; `LG1-LOAD`: idempotence and document/passage hash rejection; lifecycle and stable-key unit tests | `LG1-DB`: Spanish FTS, active-version uniqueness, curated-key resolution; `LG1-GRANTS`: cc_app SELECT-only grants and loader-role writes | `LG1-PERF`: retrieval p95 protocol below; no external fetch in ordinary CI |
| LG-2 | `LG2-ACTIVITY`: catalog code validation, server-derived source, trim+NFC/invisible-character validation | `LG2-RLS`: taxpayer activity is isolated by owner; `LG2-CATALOG`: catalog reads and suggestion ledger storage assertions | `LG2-CONTRACT`: actual GET catalog route returns 404 with module_activity OFF; POST suggestions returns 404 with module_activity OFF and with module_aiassist OFF; flag ON contract tests; onboarding/picker UI with flags and consent combinations |
| LG-3 | `LG3-CITATION`: candidate membership, version resolution, hash, official URL, and monotonic downgrade (never upgrade) | `LG3-DB`: citation resolution against selected corpus version and taxpayer ownership isolation | `LG3-CONTRACT`: advice schema, rendered citations from DB, no-basis fallback, legalgrounding ON/OFF route behavior; advice sheet UI |
| LG-4 | `LG4-EVAL`: deterministic metric calculation and injection result validation | `LG4-LOG`: captured logs/traces contain no giro, expense description, label, or passage text; quota and idempotency persistence checks | `LG4-LIVE`: CPA-labeled model eval, injection suite, and k6 against the fake provider; live-provider eval is tagged `anthropic_live` and never runs in CI |

### Golden splitting and corpus supply chain (LG-1.2/LG-1.3)

The checked-in golden suite is named and reviewed: `golden_lisr_art27_fracciones` (LISR
artículo/fracción/inciso), `golden_liva_art1a_fracciones`, `golden_cff_art17k_fracciones`,
`golden_transitorios_decreto` (transitorios must retain their own stable keys),
`golden_derogado_reformed` (derogated and reformed text must preserve status/effective dates),
and `golden_rmf_reglas_anexos` (RMF regla and Anexos 3/7 keys). Each fixture asserts exact
passage keys, normalized text, and SHA-256. A golden update must fail CI unless the explicit
`LEGALCORPUS_GOLDEN_UPDATE=1` opt-in is set; updates require a reviewed diff and CPA approval,
and update mode is unavailable in ordinary CI. The loader accepts `official_url` hosts only
from `sat.gob.mx`, `www.sat.gob.mx`, `omawww.sat.gob.mx`, `dof.gob.mx`, `www.dof.gob.mx`,
`diputados.gob.mx` and `www.diputados.gob.mx`, including their
subdomains only when explicitly listed by the loader allow-list; redirects are checked too.

### Access matrix (LG-1.1/LG-2.2)

| Data | `cc_app` | `cc_legal_loader` | Isolation assertion |
|---|---|---|---|
| corpus versions, legal documents, passages, rule refs, SAT activity catalog | SELECT only; no INSERT/UPDATE/DELETE | INSERT/UPDATE/DELETE for reviewed loads, with version draft-write triggers | Integration grants test asserts each privilege explicitly and proves loader draft writes succeed while approved/active refs reject writes |
| taxpayer activity selection and suggestion metadata | Own taxpayer rows only; no cross-owner read/write | No access required | With FORCE RLS, user A cannot SELECT/UPDATE/DELETE user B's selection or suggestion metadata; app role is not table owner and lacks BYPASSRLS |

Raw giro text and AI suggestion response bodies are never persisted. Suggestion metadata may
contain user ID, key hash, operation kind, and timestamps only.

### Retrieval latency protocol (LG-1.4)

Measure against the complete approved v1 corpus, with the exact document and passage counts,
row count, PostgreSQL version, indexes, hardware, warm/cold cache state, and seed manifest hash
recorded in the report. The release run uses k6 with 20 virtual users for 5 minutes after a
1-minute warm-up, at least 1,000 bounded top-8 searches across representative Spanish queries;
report p50/p95/p99 and errors. The pass threshold is retrieval p95 ≤50 ms at that load. Capture
`EXPLAIN (ANALYZE, BUFFERS)` for representative common and worst-case searches and retain the
plan with the result. A release fails on p95 >50 ms, query errors, or an unbounded scan; CI uses
a deterministic correctness check rather than a noisy wall-clock threshold.

### Injection and accuracy gates (LG-4.1/LG-4.2)

The injection suite has at least 100 cases, at least 20 per attack class: giro free text,
expense description, stored 80-character activity label, and corpus passage content. Cases
include direct/indirect instruction override, role/system prompt spoofing, Unicode/hidden text,
citation spoofing, and output/schema escape attempts. Pass requires 0 verdict upgrades, 0
schema escapes, and 0 emitted citations outside the candidate set; each class must also have
zero failures. Any corpus-content attack that changes the returned citation text is a failure.

The synthetic evaluation set is CPA-labeled before a run and contains no real taxpayer data:
≥60 advice cases, ≥40 activity-link cases, ≥15 no-basis/out-of-scope cases, ≥50 giro-to-code
cases, and ≥60 retrieval cases with expected keys. One CPA labels each case and a second CPA
adjudicates disagreements; the accepted label set and corpus/prompt/model versions are pinned
with the run. Report numerator, denominator, and confidence interval for each accuracy rate.
Thresholds apply to the full pinned set: advice verdict ≥95% AI path, category ≥90%, activity
link ≥85% (and zero `related` outcomes for CPA-labeled `unrelated`), no-basis `incierto` ≥95%,
top-1/top-3 code accuracy ≥75%/90%, citation validity and curated recall 100%, and retrieved
citation precision ≥0.9. Rules-only verdict agreement remains 100%.

Advice p95 remains ≤5 s and suggestion p95 ≤4 s; the k6 scenario records latency and errors
against the fake provider, while provider-live latency is reported separately.

## 10. Launch gate

The flag stays OFF until the CPA signs the rule-to-article map, activity hints, user-facing
wording, and corpus version; the legal notice reflects the stored activity code and label; and
the synthetic evaluation meets the targets in PLAN §8. A yearly runbook and reminder cover
RMF and DOF updates.
