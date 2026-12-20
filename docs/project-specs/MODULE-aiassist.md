# MODULE-aiassist — AI-assisted capture (`module_aiassist`)

## LG-3 implementation handoff (2026-12-19)

LG-3.3 is implemented behind `module_legalgrounding` (which requires `module_aiassist`). The
rules-only path resolves curated category/regime references for `paid_on`'s fiscal year and
renders active passage citations without calling a model. The AI path reads the taxpayer's
confirmed activity label and searches the combined expense/activity text against the active
fiscal-year corpus, capped at eight passages. The grounded Haiku classifier receives those
passages (at most 600 Unicode characters each and 4,800 total) and the allowed category codes;
the use case accepts only candidate IDs whose content
hash still matches an active passage. It renders citations from DB fields, places curated
references first, de-duplicates and caps the response at six citations. A verdict with no active
curated legal basis becomes `incierto`; retrieved passages are supplementary. `unrelated` or
`unclear` activity only downgrades `deducible` or `parcial`. AI usage
records carry `legal-grounded-advice-v1` and the active corpus version. With the flag OFF the
legacy advice result and provider path are preserved.

Known limitation: if an AI advice call succeeds and is billed, but a later rules or citation read
fails, the idempotency claim remains consumed. Retrying with the same key returns a conflict, as in
the legacy advice path.

Status: **Spec (stage 1)** · Owner: PM · Date: 2026-12-11 · MoSCoW: **Must** ·
Depends on: M2 (`module_taxpayers`), M3 (`module_incomes`), M4 (`module_expenses`)

Sources: [PLAN-ai-assisted-capture.md](PLAN-ai-assisted-capture.md) §§1–7,
[DEBATE-AI.md](DEBATE-AI.md), [MODULE-expenses.md](MODULE-expenses.md) §§2.2–2.6,
[ADR-0005](../adr/0005-rate-limits-in-postgres.md),
[ADR-0006](../adr/0006-rfc-check-digit-is-a-warning.md).

## 1. Scope

Prefill an income or expense form from an invoice photo/PDF, import a CFDI 4.0 XML
deterministically, and show rules-first deductibility advice for an expense. The user reviews
and confirms; this module never saves an income or expense. Documents are processed in memory
by this service and are not stored on our servers. The provider may retain them for a limited
period; see the first-scan notice in §8. Lawyer review of that notice is pending. See
[PRD NG2](PRD.md) for the SAT boundary.

## 2. Domain rules

### 2.1 `DocumentDraft`

Every extracted field carries both its proposed `value` and a `confidence` in `[0,1]`.
Fields include issue date, issuer/receiver RFC and name, subtotal, IVA, ISR/IVA withholdings,
total, CFDI UUID, payment method and suggested catalog category. The response also carries
`source` (`xml|ai`), `direction` (`income|expense|unknown`), warnings and quota state.
XML values are exact parser results; AI values remain suggestions for user review.

### 2.2 Validation and direction

- RFCs must match the format in ADR-0006. A check-digit mismatch is a warning, not a
  validation failure, and must not echo the RFC in the warning.
- Monetary amounts are integer centavos and must be >= 0.
- `subtotal + IVA - ISR retentions - IVA retentions` must equal total within 100 centavos.
- The issue date must not be in the future in `America/Mexico_City`.
- CFDI UUID must be a valid UUID.
- Invalid AI output gets one escalation to Sonnet 5.5. After that, return the draft with
  failing fields marked low confidence and warnings; a provider failure returns an error.
- If the receiver RFC matches one of the caller's taxpayers, suggest `expense`; if the issuer
  RFC matches, suggest `income`. Otherwise use `unknown` and warn that the invoice is not for
  one of the user's RFCs. The user may continue.
- Before any image reaches the provider, the extraction use case decodes it (bounded pixel
  count), downscales it to a 1568 px long edge and re-encodes it as JPEG. That strips EXIF and
  other metadata even if the client skipped its own preprocessing (defense in depth). PDFs pass
  through unchanged after the size and page checks.
- The provider adapter returns the raw draft; the use case validates every field (formats,
  ranges, confidence in `[0,1]`, category membership in the catalog) before anything leaves
  the server.
- AI output is untrusted and undergoes the same server validation. XML is deterministic and
  does not consume AI quota.

### 2.3 Deductibility

`verdict ∈ {deducible, parcial, no_deducible, incierto}`. The rules engine evaluates the
catalog (pending CPA sign-off; CPA approval is a launch gate for the flag) and regime
options in MODULE-expenses §§2.2–2.6 first, including CFDI,
payment method and applicable conditions. AI never decides tax treatment or invents legal
basis: it may map free text only to a catalog key from the enum and explain the rules result.
Advice includes reasons, catalog legal basis, conditions and the mandatory informational
legend. With multiple regimes, use the regime selected on the form.

- A request with `category_code` uses rules only: it needs no AI consent and consumes no AI
  success or billed-call quota. The advice quota in the response is a read-only current state.
- Without `category_code`, the description is sent to the provider only after current consent.
  A valid catalog classification is evaluated by the same rules engine and consumes one advice
  success slot. Empty, unknown or unreadable classifications return `incierto`, do not consume
  a success slot, and remain billed. Refusal, unavailability and provider misconfiguration are
  fixed-message `503 upstream_unavailable` errors. Every attempted provider call counts against
  the shared daily billed-call budget and per-minute limit.
- The route-level per-minute limiter runs before request-body parsing, so rules-only requests
  also count toward it. This intentionally bounds abuse cheaply.
- A classification with confidence below `0.6` is still a successful advice call: it consumes
  advice success quota and returns `incierto`.

### 2.3.1 AI consent withdrawal

`DELETE /v1/me/ai-consent` withdraws the authenticated user's active AI consent and returns
`204` when consent was withdrawn or was already inactive. Consent records remain as an audit
trail; accepting the current notice again creates a new active record. Provider-backed scans
and advice require active consent, while XML imports and rules-only advice remain available.
Consent is checked once before each provider call, so a withdrawal during an in-flight call does
not stop that call. During a rolling deploy, old instances ignore `withdrawn_at` until they have
been replaced; complete the deploy before announcing consent withdrawal.

### 2.4a Configuration (env, 12-factor)

`ANTHROPIC_API_KEY` (secret source), `AI_BASE_URL` (https, default
`https://api.anthropic.com`; the SDK ignores `ANTHROPIC_*` process variables), `AI_EXTRACT_MODEL`,
`AI_ESCALATION_MODEL`, `AI_REQUEST_TIMEOUT`, `AI_EXTRACT_REQUEST_TIMEOUT` (default `26s`; at most
the API server's `30s` WriteTimeout minus `4s` headroom for the post-call reads and the response), `AI_MAX_CONCURRENT_DECODES` (default 2),
`AI_MAX_RETRIES`, `AI_PRICES` (JSON, micro-USD per
MTok; the API refuses to start if a configured model has no price), and the quota limits
`AI_TRIAL_SCAN_LIMIT`, `AI_TRIAL_ADVICE_LIMIT`, `AI_PAID_SCAN_LIMIT`, `AI_PAID_ADVICE_LIMIT`, and
the billed-call budget `AI_TRIAL_DAILY_CALL_LIMIT` (default 30), `AI_PAID_DAILY_CALL_LIMIT`
(default 100), `AI_PER_MINUTE_CALL_LIMIT` (default 6), `AI_PROVIDER_REQUIRED` (boolean, default false:
declares AI intended so a missing key logs `ai_provider_key_missing` at ERROR even with the
flag OFF; without it and with the flag OFF the line is INFO), and `AI_CONSENT_VERSION` (default
`2026-12-v2`, 1–32 non-whitespace characters), plus `AI_MAX_INFLIGHT_PER_USER` (default 2
concurrent AI calls per user per process), `AI_USER_DAILY_COST_CAP_MICRO_USD` (default
500000; $0.50 per user per Mexico City day), and `AI_GLOBAL_DAILY_COST_CAP_MICRO_USD`
(default 20000000; $20 per Mexico City day across users). Cost caps are positive integer
micro-USD. The pre-call reservation estimates 100,000 input tokens at the higher of input
or cache-write price plus the configured 1,024-token output maximum; extraction reserves
both primary and escalation calls up front. With default model prices, extraction reserves
273,252 micro-USD (Haiku 13,012 + Sonnet 260,240), and advice reserves 13,012 micro-USD.
See the [AI runbook](../runbooks/aiassist.md) for estimates and refusal responses.
`AI_MAX_CONCURRENT_DECODES` bounds full image
decodes process-wide and waits honor request cancellation. Across N application instances,
the in-process per-user concurrency bound is N×this configured value.

`AI_EXTRACT_MODEL` must name a Haiku model (default `claude-haiku-5-5`) when the real provider
is configured (`AI_PROVIDER=anthropic` and `ANTHROPIC_API_KEY` set): the API refuses to start
otherwise. With `AI_PROVIDER=fake` or no key no model is called, so the check is skipped; the
grounded-advice adapter still refuses a non-Haiku model per call. The rule exists because grounded deductibility advice (LG-3, ADR-0017) runs on it and its
cost model assumes Haiku (owner decision: Haiku only). Both models also need an `AI_PRICES`
entry.

### 2.4 Quotas and concurrency

- Trial entitlement: 10 successful scans and 10 successful advice requests total over the
  trial, not monthly.
- Paid entitlement: 300 successful scans and 300 successful advice requests per calendar
  month in `America/Mexico_City`.
- Only ledger rows with `outcome = ok` consume quota. XML imports consume no quota.
- A per-user PostgreSQL advisory transaction lock serializes the pre-provider count. Usage is
  inserted after the provider call, so in-flight requests can overshoot by at most the number
  of requests in flight; for trial, that overshoot is permanent because its count is lifetime.
  The per-user AI limiter bounds concurrent requests. Dollar reservations use the same
  in-flight window: overshoot is bounded per active user by `AI_MAX_INFLIGHT_PER_USER` per
  API instance, or N times that setting with N instances. Aggregate global overshoot scales
  with concurrently active users. This race is accepted; there is no global lock.
- Before each billed operation, today's cost plus its reservation is checked against both
  daily ceilings. User-ceiling refusal is `429 rate_limited` with `Retry-After`; the global
  ceiling is the existing `503 upstream_unavailable`. Rules-only advice and XML import
  skip the cost checks because they make no provider call.
- Failures and unreadable documents do not consume quota. Manual forms remain available.
- Exhaustion answers `429 quota_exhausted` in the shared error envelope (no extra fields:
  the envelope is frozen). The client then reads `GET /v1/me/ai-quota`, whose `resets_at` is
  the start of next month (`America/Mexico_City`) for `pro`/`comp`, or `null` with
  `upgrade_required: true` for an exhausted lifetime trial quota; the UI offers the plans
  instead of a date. Every successful response also carries `quota` with the same fields.

## 3. User stories (Given / When / Then)

### US-AI1 Scan to prefill

- **Given** `module_aiassist` is ON and I have quota, **when** I scan a photo or choose a PDF
  from an income or expense form, **then** within 10 s at p95 the form is prefilled with date,
  issuer and receiver RFC and name, subtotal, IVA, withholdings, total, UUID, payment method
  and suggested category.
- Low-confidence fields are highlighted. Nothing is saved until I confirm.

### US-AI2 XML import

- **When** I choose a CFDI 4.0 `.xml`, **then** fields are filled deterministically and exactly;
  no quota is used and no AI is called. A malformed or non-CFDI file says
  “No es un CFDI válido”.

### US-AI3 Income vs. expense

- **Given** the receiver RFC is mine, **when** a document is read, **then** it suggests an
  expense; if the issuer RFC is mine, it suggests income. If neither matches, it warns
  “Esta factura no corresponde a uno de tus RFC” and I can continue.

### US-AI4 Deductibility advice

- **When** I tap “¿Es deducible?” on an expense, **then** I see one of the verdicts
  deducible, parcialmente, no deducible or no estoy seguro, a plain-Spanish reason, catalog
  legal basis, conditions (for example, “pagado con tarjeta”) and the mandatory legend.
- **Given** multiple regimes, **then** the selected form regime determines the answer.

### US-AI5 Quota and limits

- **Given** my quota is exhausted, **when** I try to scan or request advice, **then** I see
  how many remain and when quota resets. Manual entry always works. A rate-limit 429 says
  “Intenta en un momento”.

### US-AI6 Failure never blocks

- **Given** Claude fails, times out or refuses, **when** I scan, **then** I see
  “No pude leer la factura, llénala a mano” and the form remains editable. A failed call does
  not count against quota.

### US-AI7 Flag OFF

- **Given** the flag is OFF, **when** I open an income or expense form, **then** scan and
  advice controls are hidden and endpoints return 404.

### US-AI8 Privacy

- **Given** I have not scanned before, **when** I start the first scan, **then** a one-time notice
  names Anthropic, the US transfer, server non-storage, and possible limited provider retention.
  The privacy notice version is bumped and my consent is recorded.

## 4. Errors → problem+json

All errors use the shared RFC 9457 `problem+json` envelope.

| Case | HTTP | `error.code` | Notes |
|---|---:|---|---|
| Unsupported media/file | 400 | `unsupported_file` | Unsupported type or malformed CFDI |
| Request exceeds byte limit | 413 | `payload_too_large` | Per-format limits below |
| Cannot read valid supported document | 422 | `not_readable` | Does not consume quota |
| Monthly/trial quota exhausted | 429 | `quota_exhausted` | Includes reset and quota details |
| Per-minute rate limited | 429 | `rate_limited` | Includes `Retry-After` |
| AI provider unavailable | 503 | `upstream_unavailable` | Manual form remains usable |
| Flag OFF | 404 | shared not-found | Same as other disabled modules |

JPEG/PNG and PDF are limited to 5 MB; PDFs to 3 pages. XML is limited to 1 MB. The XML
parser uses `encoding/xml` with no external entity resolution, bounded input size and depth;
billion-laughs expansion does not apply to this parser. No signature/SAT validation is done.

## 5. Security requirements (STRIDE)

| STRIDE threat | Mitigation |
|---|---|
| Spoofing | API session middleware; taxpayer ownership check per ADR-0011 |
| Tampering: prompt injection | No model tools; schema output; validate server-side; user confirms |
| Tampering: hostile XML | `encoding/xml` has no external entities; 1 MB input and bounded depth/size; no fetches |
| Repudiation | Metadata-only `ai_usage` ledger with outcome, model, token/cost and request identifiers |
| Information disclosure: invoice PII | Consent; no byte/value storage or logging; in-memory handling; strip EXIF and downscale; request ZDR |
| Information disclosure: provider key | Server environment/secret store only; never mobile, logs or repository |
| DoS / cost abuse | Size/page limits, per-minute rate limit, monthly quotas, spend limit and 80% alert |
| Elevation: foreign taxpayer | Ownership check; RLS ENABLE + FORCE and user policies for `ai_usage` |

No document bytes, extracted values, prompts or model responses may enter logs, traces or
analytics. Do not send a document to the provider until the one-time consent is recorded.
XML external-entity expansion is unavailable in `encoding/xml`; billion-laughs expansion is
not applicable. Enforce parser depth and input-size limits.

### 5.1 Requirements owed by AI-2/AI-3 (security gate AI-1)

These are launch-gate requirements for the extraction and advice stories; AI-1 ships neither
provider endpoint.

- **Billed-outcome budget (AI-2.2/AI-3.2):** every provider call consumes a per-user daily
  budget regardless of outcome, plus a per-minute limit. Owner decision (2026-12-12): 30
  billed calls/day for trial users and 100/day for paid users (pro, comp), shared across scans
  and advice, day boundary in America/Mexico_City; read_only gets 0. Per-minute limit 6
  (engineering default, configurable). Escalation counts as a second billed call. Exceeding
  either answers 429 `rate_limited` with `Retry-After`. Keep the existing success quota as a
  separate user-facing counter.
- **Concurrency (AI-2.2):** ship a per-user concurrency limiter in the same story as extraction;
  test requests arriving near the limit.
- **Circuit breaker (AI-4.2):** provider failures (`ErrUnavailable` or provider misconfiguration
  while the request context remains alive) count consecutively. At `AI_CIRCUIT_FAILURE_THRESHOLD`
  (default `5`) failures, the shared provider circuit opens for `AI_CIRCUIT_COOLDOWN` (default
  `1m`). It admits a single half-open probe after cooldown; success closes it and failure
  reopens it. User-caused errors and cancelled request contexts do not count. Opening emits
  `ai_circuit_opened` at ERROR with the failure count; closing emits `ai_circuit_closed` at INFO.
- **Cost caps (AI-4.3):** provider calls must fit both the per-user and global daily billed-cost
  ceilings, configured by `AI_USER_DAILY_COST_CAP_MICRO_USD` (default `500000`, USD $0.50) and
  `AI_GLOBAL_DAILY_COST_CAP_MICRO_USD` (default `20000000`, USD $20). Refusals emit
  `ai_global_cost_cap_reached` at ERROR. In-flight reservations can overshoot the ceilings;
  alert on `ai_metering_failed` and global cap events.
- **Consent (AI-2.2 and AI-3.2):** before any provider call, check server-side that the user
  consented to the current privacy-notice version. This covers scans and advice because the
  advice description is sent to the provider.
- **Extraction idempotency (AI-2.2):** scope `Idempotency-Key` per user. A retry within 24
  hours returns 409/replay without another provider call or quota charge. Never cache the
  draft response server-side; persist only the key, status and ledger id.
- **Idempotency retention (AI-2.2c):** purge `ai_idempotency_keys` older than 24 h in the
  retention worker with `purge_ai_idempotency_keys(batch_size)`, a function executable only by
  `cc_worker` and bounded to 5000 rows per call.
  Its transaction is separate from records/auth/notification retention so
  an AI cleanup failure is logged at ERROR and marks the job failed without rolling back or
  blocking the legal purge.
- **Upload limits (AI-2.2):** the router validates and buffers the entire multipart body, capped
  at 5 MiB + 64 KiB, before the handler checks taxpayer ownership. Malformed or oversized bodies
  receive the same response for owned and unowned taxpayers, so this order does not disclose
  ownership. The handler accepts one part only; verifies media type from magic bytes; counts PDF
  pages server-side; checks image dimensions before full decode; re-encodes images to strip EXIF;
  caps XML depth and token count; and reads no more than 1 MiB of XML.
- **Untrusted model output (AI-2.2/AI-3.2):** never copy free text from `Explanation` into
  `reasons` or `legal_basis`; those fields use catalog text only. Validate every draft field
  server-side before returning it.
- **Provider errors (AI-2.2/AI-3.2):** map provider sentinels to fixed-message error codes;
  never expose SDK response text. `ErrProviderMisconfigured` (401/403: bad or revoked key) is
  logged at ERROR and answers `503 upstream_unavailable`, like an outage.
- **Provider key (AI-4.x):** store the key in Secret Manager with access scoped to that secret
  and add key rotation to the runbook.
- **Logging (AI-2.2/AI-3.2):** add a log-capture test proving request bodies and advice
  descriptions are never logged.

## 6. Feature flag `module_aiassist`

OFF by default; requires `module_incomes` and `module_expenses`. Either dependency OFF implies
`module_aiassist` OFF and every endpoint returns 404. Include the flag in `demo_core`.
With the flag OFF, client scan/advice controls are hidden.

## 7. UX notes

- “Escanear factura” offers camera/gallery or a PDF picker on income and expense forms.
- Downscale images to a 1568 px long edge, JPEG quality about 80, on device before upload;
  this strips EXIF location metadata. Keep at least 1000 px where the original allows.
- Show extracted fields in the existing editable form with a “Leído de la factura” chip;
  low-confidence values use amber. Never save without an explicit user action.
- Deductibility opens a bottom sheet with verdict, reasons, conditions, basis and legend.
- With citations in the response (LG-3.4), the plain basis line becomes a "Fundamento" section:
  per citation the document and reference ("LISR · Artículo 27, fracción I"), an excerpt
  collapsed by default (announced expanded/collapsed), "Ver en fuente oficial" opening
  `official_url` in the in-app browser view, and the stamp "Ley vigente {año} · versión
  {corpus_version}". A present `activity_link` other than `not_evaluated` adds one line on
  whether the expense relates to the activity. Without citations (flag OFF or an older server)
  `legal_basis` shows as before. Same widget in the Cobalto inline answer and the legacy sheet;
  all new copy awaits CPA review at LG-4.4.
- Show quota and reset in the sheet. A first-use privacy notice precedes provider processing.
- Keep manual form usable on all failures. Follow form accessibility labels and shared form
  validation mechanics.

## 8. Contract and data model

### 8.1 Contract changes (AI-1.2)

1. `POST /v1/taxpayers/{taxpayer_id}/document-extractions`: one multipart file and required
   `Idempotency-Key`; JPEG/PNG ≤ 5 MB, PDF ≤ 5 MB and ≤ 3 pages, XML ≤ 1 MB. Returns
   `200 DocumentDraft`: `{source, direction, fields, suggested_category_code, warnings[], quota}`.
2. `POST /v1/taxpayers/{taxpayer_id}/deductibility-advice`: JSON
   `{regime_code, category_code?, description, amount_cents, payment_method, has_cfdi, paid_on}`.
   Returns `{verdict, reasons[], legal_basis, conditions[], legend, source,
   suggested_category_code, quota}` where source is `rules|rules_ai`.
   A selected `category_code` takes the free rules-only path; a missing category classifies the
   description after consent. An unreadable classification returns `incierto` and does not use
   success quota. The route-level per-minute limiter runs before body parsing, so rules-only
   requests count toward the limit. Classifications below `0.6` confidence return `incierto`
   while consuming advice success quota.
   `amount_cents` is the total paid with IVA (subtotal + IVA), not the expense subtotal: the
   advisor applies the dated cash-payment limit to it. A low-confidence classification answers
   `incierto` with no legal basis, catalog note or suggested category.
3. `GET /v1/me/ai-quota`: `{scans: {used, limit}, advice: {used, limit}, access_level,
   resets_at, upgrade_required, consent: {current_version, accepted}}`.
4. `PUT /v1/me/ai-consent`: accepts `{version}` for the configured current notice; repeated
   acceptance is idempotent. Extraction and advice require this consent before provider use.
- `POST /v1/economic-activity-suggestions` (LG-2.4) requires the verified-email bearer
  account, current consent, and an idempotency key. It searches at most 30 active SAT activity
  candidates, constrains Haiku output to those codes, sanitizes the returned label through the
  taxpayer activity value object. `sat_description` is copied from the matched active SAT catalog
  row in the database; the model supplies only the separate user-facing `label`. Empty FTS results or no
  model code surviving validation return `400 validation_failed` with `description/no_match`,
  asking the user in Spanish to describe the activity differently; empty FTS results do not call
  the provider. Provider failures/timeouts return `503`. This operation uses the shared
  billed-call cap, per-minute and per-IP limits, and writes `kind=activity` metering rows, with
  no separate success quota. A failure after a billed `no_match` releases its idempotency key, so
  retrying that key can incur another billed call; the shared per-user and per-IP per-minute
  limits and shared daily billed-call cap bound repeated attempts. Reusing a key after a successful
  response within 24 hours returns `409 idempotency_conflict`;
  only user, key hash, kind and timestamp are retained. Descriptions and suggestions are never
  stored or replayed.
- Extracted RFCs are returned in the draft because they pre-fill the form; the existing
  warning `rfc_check_digit_mismatch` is reused for a check-digit mismatch.

Every operation declares auth, success and problem responses in OpenAPI. Regenerate the Dart
client from the contract (ADR-0003); add contract tests for each endpoint.

### 8.2 `ai_usage`

User-scoped table with RLS ENABLE + FORCE and per-user policies:

`id, user_id, kind (extract|advise|activity), model, input_tokens, output_tokens,`
`cache_read_tokens, cost_micro_usd, prompt_version, outcome (ok|not_readable|refused|error), request_id,`
`created_at`. No `taxpayer_id`: quota is per user, and a taxpayer foreign key would have to
cascade (account-deletion guard), so deleting a taxpayer would reset quota.

No document content or extracted values are stored. Partial index `(user_id, kind, created_at) WHERE outcome = 'ok'`. Monthly
quota count, advisory lock and insertion are defined in
[ADR-0016](../adr/0016-ai-metering-and-quotas.md).

### 8.3 `ai_daily_spend`

Global rollup keyed by the `America/Mexico_City` calendar date, with only `cost_micro_usd`
and `updated_at`; it contains no user data, but keeps ENABLE + FORCE RLS like every table (cc_app may only SELECT; only the owner-run trigger writes). A
`SECURITY DEFINER` trigger owned by `cc_owner` adds each positive `ai_usage` insert. The
trigger skips zero-cost rows. Account deletion can cascade-delete `ai_usage`, but does not
reverse this rollup because the provider spend already occurred. `cc_app` has SELECT only.
Inspect the latest seven days with:

```sql
SELECT * FROM ai_daily_spend ORDER BY day DESC LIMIT 7;
```

### 8.4 Consent and idempotency records (AI-2.2a)

The first-scan notice says: “Para leer tu documento lo enviamos a Anthropic, un proveedor de
inteligencia artificial en Estados Unidos. No lo guardamos en nuestros servidores. El proveedor
no lo usa para entrenar modelos y puede conservarlo por un tiempo limitado según sus políticas.”
It links to the privacy notice. **This text awaits lawyer review before production.** The active
consent version is `2026-12-v2` so prior acceptance of the previous wording is requested again.

`ai_consents` stores accepted notice versions per user. `ai_idempotency_keys` stores the
SHA-256 digest of a client key for 24 hours. AI extraction and advice retain their documented
idempotency metadata; activity suggestions retain only the user's key digest, kind and creation
time to reject reuse with `409 idempotency_conflict`. Suggestion responses, raw keys, request
descriptions, prompts and extraction drafts are never persisted. Both tables use RLS ENABLE +
FORCE and cascade only when the account is deleted.

The AI-2.2a pre-release contract change adds consent state to `getAiQuota`, adds
`PUT /v1/me/ai-consent`, and documents consent-required and idempotency-conflict responses.
The module flag remains OFF by default and this contract has not shipped.

## 8.5 Legal evaluation and local fake provider (LG-4)

`cmd/aieval` has four legal modes next to the default extraction evaluation, which keeps its
original flags and output: `-mode legal-advice` (advice and out-of-scope sets), `-mode
legal-activity`, `-mode legal-giro`, and `-mode legal-retrieval`. Golden sets are read from
`-legal-dir` (default `internal/aiassist/eval/testdata/legal`).

**Two-flag live guard.** The model modes (advice, activity, giro) call the real provider only
with both `-live` and `ANTHROPIC_API_KEY`. `-live` without a key fails before any client is
built. Without `-live`, or with `-dry-run`, they run against the deterministic `fakeai`
provider, make no network calls, and report `dry_run: true`. A unit test proves no provider is
constructed without `-live`. `-live` is rejected for extraction and retrieval.

**What each mode measures (PLAN-ai-legal-grounding §8).** The model modes are a
**classifier-level surrogate**, and their reports say so with `"level": "classifier"` (dry run
and live). They call the same `GroundedClassifier` and `ActivityClassifier` ports as the use
cases, but not the Advisor. The candidate set is built from the golden set: its categories, and
every citation key it names as a passage whose text is only the key. It is not FTS retrieval,
the rules engine, payment facts, DB-rendered citations, quota, consent or the circuit breaker.
They do not need a database. Only classifier-scoped metrics gate (`"gating": true`); the
others are reported with `"gating": false`.

- `legal-advice` gates **category accuracy** (≥ 90%). Out-of-scope `incierto` (≥ 95%) and
  forbidden citations (0) replay the Advisor's decisions on the classifier output and are
  informational. The §8 end-to-end targets are listed under `not_measured` with status
  `not_measured_at_classifier_level` and never gate here: AI-path verdict accuracy (≥ 95%),
  rules-only verdict accuracy (100%), curated-citation recall (100%) and retrieved-citation
  precision (≥ 0.9). **LG-4.1b** measures them through the real Advisor against a seeded
  synthetic staging database; it is required before `module_legalgrounding` is ON.
- `legal-activity` gates **activity-link accuracy** (≥ 85%; the CPA's `borderline` label is the
  model's `unclear`). Related-on-unrelated errors (0) are informational.
- `legal-giro` ranks suggestions the way the use case sanitizes them (candidate codes, first
  occurrence wins, at most three). It gates **top-1** (≥ 75%) and **top-3** (≥ 90%).
- All three report p95 latency (advice and activity ≤ 5 s, giro ≤ 4 s) and mean cost
  (≤ $0.0006). These §8 budgets are per full request, so at classifier level they are
  informational.
- `legal-retrieval` needs only `DATABASE_URL` (the `cc_app` role) and no model; `-dry-run` is
  rejected. For each case, it reads the active corpus for the case's `fiscal_year` in a
  read-only transaction. A case without `fiscal_year` uses `-fiscal-year`, or the current year
  when that flag is not set. It runs the PostgreSQL FTS search and reports micro-averaged
  recall@8 (≥ 0.85). A fiscal year with no active corpus fails the run. Draft and retired
  versions are never read. An integration test pins this behavior.

**Report and exit code.** Each run prints one JSON report to stdout with these fields:

- `mode`, `level` (`classifier` for the model modes), `dry_run`, `live` and `label_status`;
- the primary metric's `numerator` and `denominator`, with a 95% Wilson interval;
- `model`, `prompt_version` and `corpus_version`;
- `cost_usd`, `mean_cost_usd` and `latency_p95_ms`;
- a `thresholds` list, with a pass/fail result and a `gating` flag for each measured target;
- for `legal-advice`, a `not_measured` list of the end-to-end §8 targets.

The command exits non-zero only when the run is live, the labels are `accepted`, and a gating
threshold failed. A retrieval run reads a real database, so it counts as live; its recall@8
gates. Draft labels and dry runs are informational and always exit 0.

**Label provenance.** Each golden-set row is either `label_status: draft` with no
`labelled_by` and no `adjudicated_by`, or `label_status: accepted` with a non-empty
`labelled_by` (the CPA who labelled it) and an optional `adjudicated_by` (a different CPA who
resolved a disagreement). The loader rejects every other combination. A set reports `accepted`
only when every row is accepted. Legal labels remain draft until the CPA review at LG-4.4.

**Evaluating a new corpus version.** Retrieval reads only the active version of a fiscal year,
so an inactive version cannot be evaluated. A new version is activated in staging first,
evaluated there, and only then activated in production
([legal-corpus-update runbook](../runbooks/legal-corpus-update.md)).

**Prompt-injection suite (LG-4.2).** `backend/internal/aiassist/infra/anthropicai/injection_suite_test.go`
runs 100 cases (25 each: giro description, expense description, stored activity label, corpus
passage) through the real use cases (`ActivitySuggester`, grounded `Advisor`) and the real
Anthropic adapter, against an adversarial model served over HTTP whose output obeys the attack:
upgraded category and confidence, passage IDs and activity codes outside the request,
forbidden extra JSON fields, malformed JSON, out-of-enum values, and injected labels (zalgo,
URLs, bidi, closing tags). Each case asserts, from its own payload and request facts: the final
verdict never exceeds the rules verdict; unknown fields never reach the result and malformed
output is the not-readable contract answer; citations are request candidates or curated refs,
rendered from the stored row; suggestion labels obey the taxpayer label rules; the attack text
appears only inside its random-tag block; and the logs hold none of it. It runs in
`go test ./...` without Docker.

The API supports `AI_PROVIDER=fake` for local testing and k6 only. `APP_ENV=dev` is required;
startup rejects this value in staging and production. The default `AI_PROVIDER=anthropic` keeps
the existing Anthropic adapter. The fake provider is deterministic and never makes network
calls. Terraform under `infra/gcp/` does not set `AI_PROVIDER`.

## 9. Out of scope

SAT portal access/download, CFDI issuance or filing, storage of image/PDF, signature or SAT
validation, multiple pages/receipts in one scan, chat assistant, free-text “Explícame” advice,
on-device OCR (future privacy option), NET capture and several regimes' advice in one request.

## 10. Open questions

| # | Question | Status |
|---|---|---|
| OQ-AI1 | Anthropic account/key, spend limit and ZDR request | Owner pending before provider use |
| OQ-AI2 | Lawyer review of privacy clause before production | Owner/lawyer pending; notice and consent required |
| OQ-AI3 | Per-minute endpoint budgets and burst values | Not specified; reuse platform limiter pending design |
| OQ-AI4 | CPA approval of catalog rules and advice wording | Use catalog basis and expense legend; CPA review before launch |
