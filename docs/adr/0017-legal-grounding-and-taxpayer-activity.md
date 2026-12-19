# ADR-0017 — Legal grounding of the advisor and the taxpayer's economic activity (giro)

| Field | Value |
|---|---|
| Status | **Accepted** |
| Date | 2026-12-18 |
| Related | [PLAN-ai-legal-grounding.md](../project-specs/PLAN-ai-legal-grounding.md), [ADR-0015](0015-llm-provider-and-integration.md) (LLM provider) and [ADR-0016](0016-ai-metering-and-quotas.md) (AI metering); [ADR-0004](0004-domain-unicode-normalization.md), [ADR-0011](0011-access-and-authorization.md), [MODULE-expenses](../project-specs/MODULE-expenses.md) §2.2, design `docs/design/cobalto/Giro.dc.html`, `Capturar.dc.html`, `Ajustes.dc.html` |
| Owner | architect |

## Context

The owner asked for two things (2026-12-15/16):

1. During onboarding, ask "¿A qué te dedicas?" so the AI identifies the taxpayer's
   *actividad económica* (giro). The advisor then uses it to judge whether an expense is
   *estrictamente indispensable* (LISR art. 27 fr. I).
2. Have the AI "know all of the Miscelánea and the SAT laws" so the app works according to the
   law.

An LLM cannot reliably memorize the law. Its training data has a cutoff (June 2026 for the
current models, per the [models overview](https://platform.claude.com/docs/en/models/overview)),
and it cannot track yearly changes. The RMF 2026 was published in the DOF on 2025-12-28. It
then had at least five *resoluciones de modificaciones* during 2026, and the SAT also posts
*versiones anticipadas* that are not yet law. The consolidated LISR on the Cámara de Diputados
index shows a reform published in the DOF on 2026-11-13. The text in force therefore changes
during the year, not only on January 1.

What existed before this ADR (the AI epic, merged to `dev`):

- The deductibility verdict comes from a deterministic, CPA-pending rules catalog: per regime,
  category codes and a `legal_basis` string.
- Haiku 5.5 only maps free text to one of the regime's category codes, using structured
  output.
- Confidence below 0.6 returns `incierto`.
- Model prose is never shown to the user.

These invariants stay.

Size of the official corpus: LISR, LIVA, CFF, RLISR, RLIVA and RCFF, plus the RMF with
Anexos 3 and 7, come to roughly 1.2–1.5 M tokens. This is an estimate from page counts, and
LG-1 measures it with the token-counting API. The total is above the 1 M-token context window
of Haiku 5.5 and Sonnet 5.5
([context windows](https://platform.claude.com/docs/en/build-with-claude/context-windows)).

## Options considered

### A. Long context: put the full laws in the prompt and cache them

- **It does not fit.** The full corpus is over 1 M tokens, so a subset would have to be
  hand-picked anyway.
- **It is expensive.** Haiku 5.5 charges higher rates above 100 k prompt tokens: $0.50 input,
  $0.625 for a 5-minute cache write, $0.05 for a cache read and $2.50 output, all per MTok
  ([pricing](https://platform.claude.com/docs/en/about-claude/pricing)). For a 400 k-token
  subset (LISR + LIVA):
  - each cache hit costs about $0.02;
  - each cache write costs about $0.25;
  - the cache lives 5 minutes, or 1 hour at a 2× write price
    ([prompt caching](https://platform.claude.com/docs/en/build-with-claude/prompt-caching));
  - with our sparse traffic most calls would write the cache, so a call costs about
    $0.02–0.25.

  That is 50–600× the grounded call chosen below.
- **Recall gets worse with size.** Anthropic's own docs say "As token count grows, accuracy
  and recall degrade" (context rot).
- **Citations would not be verifiable** unless they are combined with option C.
- **Rejected.**

### B. RAG: retrieve the relevant passages per question

The corpus is stored as article- and *regla*-level passages, and a few are retrieved per
question. Three ways to build the index:

| Index | Pros | Cons | Verdict |
|---|---|---|---|
| **B1. PostgreSQL full-text search** (`spanish` config, GIN index; accents stripped in Go at ingest and at query time per ADR-0004, so no extension is needed) | No new infrastructure or vendor, no new data transfer. Deterministic and explainable. Search is a GIN lookup, about O(log n + k) for n ≈ 20 k passages, in ≤ 50 ms. Corpus updates are plain SQL. | Weak on synonyms ("laptop" vs. "equipo de cómputo"). Mitigated: the primary passages come from a curated rule → article map, and FTS only adds candidates. The query also includes the catalog category name and the activity label, not only the user's words. | **Chosen** |
| B2. pgvector + embeddings | Better semantic recall. | Anthropic offers no embedding model ([embeddings](https://platform.claude.com/docs/en/build-with-claude/embeddings) names Voyage AI). That means a second processor receiving user text (privacy notice and consent change), a new key, a new extension on the managed database and a re-embedding job each year. | Deferred. Revisit only if the eval's retrieval recall misses its target (PLAN §8). |
| B3. Managed retrieval service (cloud "knowledge base" products) | No index to run. | New vendor, a new US data transfer, cost, lock-in, and corpus versions we don't control. | Rejected |

### C. Anthropic citations: `document` or `search_result` blocks with citations enabled

- Both features are stable, ZDR-eligible and supported on `claude-haiku-5-5`
  ([citations](https://platform.claude.com/docs/en/build-with-claude/citations),
  [search results](https://platform.claude.com/docs/en/build-with-claude/search-results)).
- The API guarantees "valid pointers to the provided documents", and `cited_text` does not
  count toward output tokens.
- **Blocking limitation:** "Citations cannot be used together with structured outputs … the API
  returns a 400 error". The same is stated in
  [structured outputs](https://platform.claude.com/docs/en/build-with-claude/structured-outputs).
- Our safety model depends on enum-constrained structured output. With citations we would have
  to accept free model prose and parse it. Citations are also pointers into what we sent, so
  they prove the passage was in the prompt, not that it is relevant.
- **Not used for the verdict path.** It remains the right tool for a later free-text
  "Explícame" (a Could in the AI epic), with `search_result` blocks built from our passages.

### D. Files API to host the corpus

- File content is still billed as input tokens on every call.
- It is **not ZDR-eligible**: files are kept until deleted or expired.
- Files are scoped to the workspace
  ([Files API](https://platform.claude.com/docs/en/build-with-claude/files)).
- It solves nothing that B1 doesn't. **Rejected.**

### E. Fine-tuning on the law

- Not available for these models through the Claude API.
- It would also bake one year's law into the model weights: there would be no citations, no
  versioning, and a retrain every time the RMF changes.
- **Rejected.**

## Decision

### 1. Versioned official corpus in PostgreSQL, retrieved with FTS (B1)

**Sources.** Only official, public texts:

- the DOF ([dof.gob.mx](https://www.dof.gob.mx/)) for the RMF and its annexes;
- the consolidated laws and reglamentos from the Cámara de Diputados
  ([LeyesBiblio](https://www.diputados.gob.mx/LeyesBiblio/index.htm)), checked against the DOF
  decrees;
- SAT copies of the annexes
  ([RMF 2026 Anexo 6, DOF 2025-12-28](https://www.sat.gob.mx/minisitio/NormatividadRMFyRGCE/documentos2026/rmf/anexos/Anexo-6-RMF-2026_DOF-28122025.pdf)).

SAT *versiones anticipadas* are excluded until they appear in the DOF. Court rulings,
PRODECON opinions and commercial compilations are out of scope.

**Licensing.** LFDA art. 14 fr. VIII excludes "textos legislativos, reglamentarios,
administrativos o judiciales" from copyright protection, provided that published copies "se
apeguen al texto oficial"
([LFDA](https://www.diputados.gob.mx/LeyesBiblio/ref/lfda.htm)). We therefore show the text
verbatim, store its hash and link to the official source. We never paraphrase it as if it were
the law.

**Versioning.**

- A `corpus_version` (for example `2027.0`, then `2027.1` after each DOF modification) is an
  immutable set of documents. Each document records:
  - its DOF date and `effective_from`;
  - the source URL and retrieval date;
  - its SHA-256.
- Advice uses the active version for the fiscal year of `paid_on`.
- A version goes from `draft` to `approved` (CPA sign-off) to `active` to `retired`.
- Retired versions stay in the database, so past answers stay auditable.

**Ingestion.** Offline CLIs (`cmd/corpusingest`, `cmd/corpusload`, and `cmd/rulerefs`):

- downloads the sources;
- verifies TLS and the pinned hashes;
- splits the text into passages: *artículo / fracción / inciso*, and *regla* for the RMF;
- writes a reviewable dataset directory with `manifest.json`, `.source` snapshots and JSONL
  passage files, where the yearly diff shows exactly which articles changed;
- loads the directory idempotently with `corpusload load -dir <dataset-dir>`. The loader
  re-extracts and re-splits each verified source snapshot and compares every passage field in
  order. The CPA signs the canonical content digest shown by dry-run; approval requires that
  value with `-content-digest`.

The API checks at startup that the configured fiscal year's active version is present. If it is
missing, the advisor falls back to rules-only and logs a reason code. It never answers from a
stale or partial corpus without saying so.

### 2. Curated citations are the primary basis, and the model only selects extras

**Curated map.** `rule_legal_refs` maps each catalog rule (regime × person type × category) to
stable passage keys, such as `LISR:27:I` or `RMF:3.3.1.x`. The map is CPA-reviewed. A CI test
fails if any key does not resolve in an `approved` or `active` version, which is how article
renumbering is caught.

**Rules-only path** (`category_code` given). The response cites the curated passages with no
AI call, no consent and no quota. The current invariant is unchanged.

**AI path** (free-text description). One Haiku 5.5 call with structured output:

- **Input:**
  - the cached system prompt;
  - the regime's category enum;
  - the taxpayer's activity (SAT code, description and label);
  - the description;
  - up to 8 FTS candidate passages, inside a delimited data block and each with a
    server-generated ID.
- **Output** (`{category, confidence, activity_link, passage_ids}`):
  - `category` is an enum of catalog codes;
  - `activity_link` is one of `related | unrelated | unclear`;
  - `passage_ids` is an enum restricted to the IDs sent in this request, at most 2.
- **The server then:**
  - computes the verdict from the rules;
  - adds the curated citations;
  - adds the selected passages labelled `origin: retrieved`, rendering their text from **our
    database**, never from model output.

**Verifying that a citation exists.** A citation is shown only if all four checks pass:

1. its ID was in the request's candidate set (the enum enforces this, and the server checks
   again);
2. it resolves to a row in the `corpus_version` used for the request;
3. the stored SHA-256 matches the text;
4. the document has an official URL.

A fabricated citation is therefore impossible by construction. Relevance is measured by the
eval (PLAN §8).

**The model can only make an answer more cautious.**

- `activity_link = unrelated | unclear` downgrades the verdict to `incierto`, with a templated
  reason.
- `related` only adds a templated, CPA-worded reason, such as "Parece relacionado con tu
  actividad: {label}". It never upgrades a rules verdict.
- Confidence below 0.6, no curated passage in force, or a failed `activity_link` all give
  `incierto`.
- Model prose is never rendered.

**No Sonnet escalation on advice** by default (owner decision D2). `incierto` is the safe
fallback, and escalation would multiply the cost about 15×.

**Audit trail.** Each advice response returns:

- `corpus_version`;
- `rules_version`, the catalog seed version;
- the citation IDs.

`ai_usage` gains `corpus_version` and `prompt_version` (metadata only, per ADR-0016). Together
with the immutable corpus, any past answer can be reproduced.

### 3. Taxpayer economic activity (giro)

**Catalog.** The SAT *Catálogo de Actividades Económicas* (RMF Anexo 6) is loaded into a
global, versioned `economic_activities` table with:

- group and subgroup;
- `clave`;
- description;
- *actividades que incluye*.

The RMF 2026 version is the *novena modificación* to the 2014 annex, so the loader uses the
SAT compiled text. It is reference data: no user data, SELECT-only for the app role, and no RLS
needed.

**Stored on `taxpayers`** (per RFC, because each taxpayer has its own giro):

| Column | Content |
|---|---|
| `economic_activity_code` | FK `(catalog_version, code)` |
| `economic_activity_label` | 1–80 characters, user-confirmed, ADR-0004 normalization, like `display_name` |
| `economic_activity_source` | `manual \| ai \| csf` |
| `economic_activity_confirmed_at` | timestamp |

- The columns are additive and nullable. They are covered by the existing `taxpayers` RLS
  (ENABLE + FORCE, owner policies) and the ADR-0011 ownership checks.
- The name `economic_activity` avoids a clash with the 625 regime option `activities`.

**The free-text answer to "¿A qué te dedicas?" is never stored or logged.**

- It goes to the provider once, after AI consent, and stays in memory for that request only.
- An occupation is personal data, and free text can carry sensitive data (health, religion),
  which is why it is not kept.
- The label is short, confirmed by the user, editable in Ajustes, and treated as user input
  everywhere.
- The label is not encrypted at application level, the same as `display_name`. It sits under
  RLS and is never logged.

**Identification flow.**

1. FTS over the catalog returns up to 30 candidates for the text.
2. One Haiku call with structured output: an enum of those 30 codes, plus a label of at most
   80 characters, plus a confidence.
3. The app shows the top suggestion with "¿No es correcto? Elegir otra", which opens a
   searchable, cursor-paginated catalog picker that uses no AI.

- If the user declines AI consent, only the picker is shown.
- The CSF import, when merged, may pre-fill the activity deterministically
  (`source = csf`) by exact match of the normalized description.

**The "Gastos que suelen ser deducibles para ti" chips** come from a CPA-reviewed
`activity_category_hints` table (activity group → catalog categories). They are never
model-generated.

### 4. Updates

Each year, when the new RMF is published (usually in late December), and after each DOF
modification:

1. Run ingestion.
2. Diff the manifest.
3. CPA review of changed passages, the rule map and the hints.
4. Approve and activate.

A scheduled reminder and the runbook `docs/runbooks/legal-corpus-update.md` drive the
process. Until a fiscal year has an active version, advice for that year is rules-only with
the "fundamento pendiente" reason.

## Consequences

**Cost per advice call** (Haiku 5.5 at ≤ 100 k tokens: $0.10 input, $0.01 cache read,
$0.125 5-minute cache write and $0.50 output, per MTok):

| Part | Tokens | Cost |
|---|---|---|
| Uncached input (8 passages plus text) | ≈ 2.6 k | $0.00026 |
| Cached system prompt | ≈ 1.5 k | $0.000015 |
| Output (including low-effort thinking) | ≤ 0.3 k | $0.00015 |

- **Total:** about $0.0004 per call, or $0.0006 when the cache write misses.
- That is about $0.0003 more than the current classifier.
- The activity suggestion costs about $0.0003, once per taxpayer.
- Rules-only advice costs $0.

**Latency.** FTS takes 50 ms or less. With the AI, p95 is at most 5 s (budget to be measured
in the eval). Rules-only stays at a p95 of 300 ms or less.

**Operations.** Each corpus update has to be run and signed off by a CPA, and that work
recurs every year. The manifest diff keeps it reviewable. Repo growth is a few MB per year of
public text.

**Safety.**

- No fabricated citations, by construction.
- Relevance and activity-link quality are statistical, and are measured before the flag goes
  ON and every year after.
- The verdict is still deterministic and CPA-gated.

**Privacy.** No new processor and no new data category sent to Anthropic beyond what the AI
consent covers. The aviso still needs a line for the stored activity code and label.

**Dependencies.** Everything that calls the model builds on the AI epic (`module_aiassist`),
which is on `dev`. The corpus, the catalog, the activity columns and the manual picker do not.

**Reversibility.** The module is behind the flags `module_legalgrounding` and
`module_activity`. Turning the flags OFF falls back to the current advisor. The schema change
is additive.
