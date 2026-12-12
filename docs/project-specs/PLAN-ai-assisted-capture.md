# PLAN — Epic AI: AI-assisted capture with Claude

Status: **approved by owner** (2026-12-11)
Epic branch: `epic/AI-ai-assisted-capture` (from `dev`)
Owner request (2026-12-11): "comienza con la integración AI usaremos Claude".
Related: PLAN-csf-import.md (CSF story, approved, in progress), NET capture (separate plan, later).

## 1. Problem, metrics, scope (@pm, @product-owner)

**Problem.** Typing an invoice into the app takes 1–2 minutes and is error-prone: subtotal vs.
total, IVA, withholdings, RFC, CFDI UUID. Users also don't know whether an expense is
deductible in their regime, and the category hint alone doesn't answer that.

**Success metrics** (measured in the dev/staging eval and, after launch, in product analytics):
- M1. Median time to record an invoice ≤ 20 s (today ~90 s, estimated).
- M2. Field accuracy on the synthetic eval set: ≥ 98% on totals and RFC, ≥ 95% on the other fields.
- M3. ≥ 60% of new records created from a scan within 30 days of launch.
- M4. AI cost ≤ 5 MXN per active user per month (p95 user), against 209–254 MXN net per plan.

**MoSCoW**
- **Must**
  - Scan an invoice or receipt (photo or PDF) and pre-fill the income or expense form.
  - Import a CFDI XML deterministically (no AI, no quota).
  - The user always reviews and confirms. Nothing is saved without a tap.
  - Deductibility advice for an expense that is rules-first and grounded in our CPA-reviewed
    catalog, with the mandatory legend.
  - Anthropic key on the server only; per-user quota; module flag; usage metering.
  - Privacy notice update with a consent version bump before any production use.
- **Should**
  - Confidence per field with low-confidence fields highlighted.
  - Escalation to a stronger model when validation fails.
  - Spend alerts.
- **Could**
  - Several pages or several receipts in one scan.
  - "Explícame" free-text question about an expense.
- **Won't (this epic)**
  - Storing the image or PDF.
  - SAT portal download (NG2 remains for portal and e.firma).
  - Filing anything (NG1 remains).
  - NET capture (separate plan).
  - Chat assistant.

**PRD changes.**
- NG2 narrows to "no SAT portal connection and no CFDI download". Importing an XML or PDF the
  user already has becomes in scope.
- NG1 stays. The advisor is informational and always shows the legend.

### User stories and acceptance criteria

- **US-AI1 Scan to pre-fill.**
  - Given the flag is ON and I have quota, when I tap "Escanear factura" on the income or
    expense form and take a photo or pick a PDF, then within 10 s (p95) the form fills in
    date, issuer and receiver RFC and name, subtotal, IVA, withholdings, total, CFDI UUID,
    payment method and a suggested category.
  - Low-confidence fields are highlighted.
  - Nothing is saved until I confirm.
- **US-AI2 XML import.**
  - When I pick a `.xml` CFDI 4.0, then the fields fill from the XML exactly.
  - No quota is used and no AI is called.
  - A non-CFDI or malformed file shows "No es un CFDI válido".
- **US-AI3 Income vs. expense.**
  - If the receiver RFC is mine, the scan proposes an expense; if the issuer RFC is mine, an
    income.
  - If the RFC is not one of my taxpayers, I get the warning "Esta factura no corresponde a uno de tus RFC"
    and can still continue.
- **US-AI4 Deductibility advice.**
  - When I tap "¿Es deducible?" on an expense, I see a verdict: deducible, parcialmente,
    no deducible, or no estoy seguro.
  - The answer includes the reason in plain Spanish, the legal basis from our catalog, the
    conditions (for example "pagado con tarjeta"), and the mandatory legend.
  - With several regimes, the answer is for the regime selected on the form.
- **US-AI5 Quota and limits.**
  - When my monthly quota is used up, I see how many scans I have left and when it resets.
    The manual form always works.
  - A 429 shows "Intenta en un momento".
- **US-AI6 Failure never blocks.**
  - If Claude fails, times out or refuses, I see "No pude leer la factura, llénala a mano"
    and the form stays editable.
  - A failed call does not count against my quota.
- **US-AI7 Flag OFF.** The scan and advice buttons are hidden and the endpoints return 404,
  the same as other modules.
- **US-AI8 Privacy.**
  - Before the first scan I see a one-time notice naming Anthropic, the US transfer, that our
    servers do not store the document, and that the provider may retain it for a limited time.
    The wording awaits lawyer review.
  - The aviso de privacidad version is bumped and my consent is recorded.

## 2. Design (@architect, @tech-lead)

### 2.1 Shape

```
mobile ──multipart──▶ Go API /v1/taxpayers/{id}/document-extractions ──▶ usecase ExtractDocument
                                                         │                 ├─ CFDI XML? → cfdixml parser (no AI)
                                                         │                 └─ image/PDF → port DocumentReader → adapter anthropic (Haiku 5.5)
                                                         │                                  └─ validation fails → one retry on Sonnet 5.5
mobile ──JSON──▶ /v1/taxpayers/{id}/deductibility-advice ──▶ usecase AdviseDeductibility
                                                              ├─ rules engine (catalog §2.2–2.6 of MODULE-expenses)
                                                              └─ port CategoryClassifier → anthropic (only to map free text → catalog key + explain)
```

- **New module** `aiassist` in `backend/internal/`, hexagonal like the others:
  - domain: draft and verdict types and validation;
  - usecase;
  - ports `DocumentReader` and `CategoryClassifier`;
  - infra: `anthropic` adapter, `cfdixml` parser, `ai_usage` repository.
- The domain imports no SDK. Tests use fakes; one opt-in live smoke test is tagged
  `//go:build anthropic_live`, never runs in CI, and needs `ANTHROPIC_API_KEY`.
- **SDK.** Official `github.com/anthropics/anthropic-sdk-go`. This is a new dependency and
  needs owner approval. Configuration comes from env (12-factor):
  - `ANTHROPIC_API_KEY` (secret store in prod, never in the repo or the app);
  - `AI_BASE_URL=https://api.anthropic.com` (must be an HTTPS URL; SDK ambient endpoint/auth defaults are disabled);
  - `AI_EXTRACT_MODEL=claude-haiku-5-5`;
  - `AI_ESCALATION_MODEL=claude-sonnet-5-5`;
  - optional `AI_PRICES` JSON model-to-price table (`input`, `output`, `cache_read`, `cache_write`, micro-USD per million tokens); defaults to the verified price table, and startup fails if either configured model is missing;
  - timeouts.
- **Structured outputs.** The model returns JSON that matches a schema, with an enum of our
  category keys and no free-form legal text. Prompt caching covers the system prompt and the
  catalog. Effort is `low` for extraction.
- **Model output is untrusted input.** The server validates every field:
  - RFC format and check digit (ADR-0006);
  - amounts ≥ 0 and within limits;
  - `subtotal + iva − retentions ≈ total` with a tolerance;
  - date not in the future;
  - UUID format.
  A failed check triggers one escalation, then returns with the failing fields flagged.
- **Prompt injection.** The document can contain text aimed at the model. The model has no
  tools and can only fill schema fields. The output is validated and a human confirms, so the
  worst case is a wrong pre-fill the user sees.
- **No persistence of documents.** Bytes live in memory for the request only and are never
  logged. Only the extracted draft is returned. Saving goes through the existing incomes and
  expenses endpoints, which keep their own validation and caps.
- **CFDI XML.** The parser uses Go's `encoding/xml`, which resolves no external entities, so
  XXE does not apply. Size limit 1 MB. CFDI 4.0 namespaces. It reads Emisor, Receptor,
  SubTotal, Total, Impuestos (traslados and retenciones), TimbreFiscalDigital UUID and
  MetodoPago. No signature or SAT validation in this epic (Could, later).

### 2.2 Contract (spec-first, `docs/api/openapi.yaml`)

- `POST /v1/taxpayers/{taxpayer_id}/document-extractions`
  - Request: `multipart/form-data`, one file. JPEG/PNG ≤ 5 MB, PDF ≤ 5 MB and ≤ 3 pages, or
    XML ≤ 1 MB. Requires the Idempotency-Key header.
  - `200 DocumentDraft`:

    ```
    {source: xml|ai, direction: income|expense|unknown, fields: {…each with value + confidence},
     suggested_category, warnings[], quota: {used, limit, resets_at}}
    ```

  - Errors use problem+json:
    - `400 unsupported_file`
    - `413`
    - `422 not_readable` (does not consume quota)
    - `429` with Retry-After (rate limit) or `quota_exhausted`
    - `404` when the flag is OFF
    - `503 upstream_unavailable`
- `POST /v1/taxpayers/{taxpayer_id}/deductibility-advice`
  - Request: `{regime_code, category_code?, description, amount_cents, payment_method, has_cfdi, paid_on}`
  - `200`: `{verdict, reasons[], legal_basis, conditions[], legend, source: rules|rules+ai, quota}`
- `GET /v1/me/ai-quota` returns `{scans: {used, limit}, advice: {used, limit}, resets_at}`.
- Contract tests for every endpoint. The Dart client is regenerated (ADR-0003).

### 2.3 Data

- New table `ai_usage`, created by a migration with RLS ENABLE + FORCE and per-user policies:

  ```
  id, user_id, taxpayer_id, kind (extract|advise), model,
  input_tokens, output_tokens, cache_read_tokens,
  cost_micro_usd, outcome (ok|not_readable|refused|error),
  created_at
  ```

  - No document content and no extracted values are stored.
  - Index `(user_id, created_at)`.
  - Quota is a count per calendar month in America/Mexico_City, counting only `outcome = ok`.
  - The count and the insert run in one transaction with an advisory lock per user, so two
    parallel scans can't exceed the limit.
  - RLS isolation tests: user A cannot read user B.
- The per-minute rate limit reuses `platform/ratelimit` (ADR-0005).

### 2.4 Mobile (Flutter)

- "Escanear factura" on the income and expense forms, opened with camera or gallery
  (`image_picker`, new package) or a file (`file_picker`, already approved for CSF).
- Images are downscaled on device to a 1568 px long edge, JPEG q≈80, before upload. This
  cuts tokens and upload time and strips EXIF (location).
- A review state on the form shows filled fields with a "Leído de la factura" chip, and
  low-confidence fields in amber.
- "¿Es deducible?" opens a bottom sheet with the verdict, conditions and legend.
- A one-time AI privacy notice; quota shown in the sheet.
- Accessibility labels; widget tests with the flag ON and OFF.

### 2.5 ADRs

- **ADR-0015 LLM provider and integration.** Covers:
  - Anthropic Claude through a server-side proxy;
  - Haiku 5.5 with escalation to Sonnet 5.5;
  - structured outputs;
  - output treated as untrusted;
  - no document storage;
  - a provider port so the model and provider can be swapped;
  - data transfer to the US.
- **ADR-0016 AI metering and quotas.** Covers the `ai_usage` ledger, monthly quota semantics,
  only successful calls counting, advisory-lock concurrency and the spend alerts.
- (ADR-0014 stays reserved for CSF.)

### 2.6 Security (STRIDE before code, AI-1)

| Threat | Mitigation |
|---|---|
| Spoofing: calls without a session | Same auth middleware as the API |
| Tampering: prompt injection in the document | No tools, schema-only output, server validation, user confirmation |
| Repudiation | `ai_usage` ledger with request id |
| Information disclosure: images contain third-party PII and the key could leak | No storage, no logging of bytes or values, EXIF stripped, key only in the server secret store, ZDR requested from Anthropic, aviso updated |
| DoS and cost abuse | Size limits, per-minute rate limit, monthly quota, console spend limit, alert at 80% of the monthly budget |
| Elevation: extraction for a taxpayer that isn't mine | Taxpayer ownership check (ADR-0011), RLS |

### 2.7 Cost (Haiku 5.5: $0.10 / $0.50 per MTok)

- **One scan:** about 1.6 k image tokens after downscale, about 2 k prompt tokens (mostly
  cached) and about 0.4 k output tokens. That is about $0.0005 (0.01 MXN).
- **With escalation:** at a 10% escalation rate to Sonnet, about $0.0015 average per scan.
- **Heavy user** (100 scans and 100 advice requests per month): under $0.25, about 5 MXN.
  M4 holds with a wide margin.

## 3. Breakdown (@project-manager)

| ID | Story / subtask | Owner | Depends | Estimate |
|---|---|---|---|---|
| **AI-1** | **Foundations** | | | **3–4 d** |
| AI-1.1 | MODULE-aiassist spec, PRD NG2 change, STRIDE, ADR-0015/0016 | pm, security, architect | — | 0.5 d |
| AI-1.2 | OpenAPI contract for the 3 endpoints, lint, regenerate the Dart client | architect | 1.1 | 0.5 d |
| AI-1.3 | Migration: flag `module_aiassist` (OFF, in the demo_core preset) and `ai_usage` with RLS and isolation tests | db-sr | 1.1 | 0.5–1 d |
| AI-1.4 | Quota service (advisory lock) + `GET /v1/me/ai-quota` + flag ON/OFF tests | backend-sr | 1.2, 1.3 | 0.5–1 d |
| AI-1.5 | Anthropic adapter behind ports, config from env, timeouts/retries, usage → ledger, fake for tests | backend-sr | 1.1 | 1 d |
| **AI-2** | **Document extraction** | | AI-1 | **4–6 d** |
| AI-2.1 | CFDI 4.0 XML parser (table tests with synthetic XML) | backend-sr | — | 0.5–1 d |
| AI-2.2 | Extraction use case: validation, escalation, direction detection, endpoint, contract tests; per-user concurrency limiter (test near the limit), billed-outcome daily + per-minute budget (owner decision: trial 30/day, paid 100/day, 6/min), server-side current-notice consent, per-user 24 h `Idempotency-Key` replay/409 without a second provider call or quota charge (store key/status/ledger id only), route-specific 5 MB cap before multipart parsing, one part, magic-byte type check, server PDF page count, image dimension check before decode + re-encode to strip EXIF, XML depth/token caps + 1 MB read limit, validate every draft field, fixed provider error messages, and log-capture test | backend-sr | 1.4, 1.5, 2.1 | 1–1.5 d |
| AI-2.3 | Eval set: about 30 synthetic invoices and receipts (PDF + photo-like renders, fake data), accuracy script, cost report | qa-sr | 1.5 | 1 d |
| AI-2.4 | Mobile scan flow: picker, downscale, review state, errors, privacy notice, widget tests | Claude (Flutter) | 1.2 | 1.5–2 d |
| **AI-3** | **Deductibility advisor** | | AI-1 | **2–3 d** |
| AI-3.1 | Rules engine over the MODULE-expenses catalog §2.2–2.6, per regime (pure, table tests) | backend-sr | — | 1 d |
| AI-3.2 | Classifier (free text → catalog key + explanation) + endpoint + contract tests; billed-outcome daily/per-minute budget, server-side current-notice consent before sending descriptions, catalog-only reasons/legal basis (never model `Explanation`), fixed provider error messages and log-capture test | backend-sr | 1.5, 3.1 | 0.5–1 d |
| AI-3.3 | Mobile "¿Es deducible?" sheet + tests | Claude (Flutter) | 1.2 | 0.5–1 d |
| **AI-4** | **Launch readiness** (owner-blocked parts) | | AI-2, AI-3 | **1–2 d + owner** |
| AI-4.1 | Aviso de privacidad update + consent version bump; consent version is checked server-side before scan and advice provider calls | pm + owner's lawyer (Q10) | — | owner |
| AI-4.2 | Spend alert + metrics (tokens, latency, escalation, refusals); alert on metering-failure ERROR and circuit-break after N consecutive failures; Secret Manager key scoped to that secret + rotation runbook entry | devops-sr | AI-2 | 0.5 d |
| AI-4.3 | k6 load test of the extraction endpoint against the fake (p95 budget) | qa-sr | AI-2 | 0.5 d |
| AI-4.4 | CPA review of the advisor rules and wording (WH-17 style) | owner | AI-3 | owner |

- **Critical path:** AI-1.1 → 1.2 → 1.4 → 2.2 → 2.4 → AI-4. AI-3 runs in parallel with AI-2.
- **Total:** 10–15 working days, plus the owner items.
- Delivery: each story is its own `story/AI-n-*` branch from the epic branch, with subtask PRs
  given a light review. Each story PR goes into the epic branch, and the epic PR goes to
  `dev`, with full gates (qa-sr + code-reviewer + security, because it touches personal data).

## 4. Risks (@eng-manager)

| Risk | Impact | Mitigation |
|---|---|---|
| Hallucinated amounts or RFC | Wrong tax figures | Server validation, escalation, user confirms, eval gate M2 before the flag goes ON |
| Advice read as tax advice | Legal | Rules-first, catalog-grounded basis, mandatory legend, CPA review, verdict "no estoy seguro" allowed |
| PII sent to a third party (US) | Privacy / LFPDPPP | Aviso update, consent, no storage, ZDR request, lawyer (Q10) |
| Cost runaway or abuse | Margin | Quota, rate limit, size limits, console spend limit, alert |
| Claude outage or refusal | Feature down | Never blocks; manual form; 503 with a clear message; failures don't consume quota |
| Photo quality | Low accuracy | Downscale but keep ≥ 1000 px; retake hint on `not_readable` |
| SDK or model changes | Breakage | Model IDs in env, provider port, pinned SDK version, Dependabot |

## 5. Debate (@scrum-master) — summary of `DEBATE-AI.md`

- **Agreed:**
  - Server-side proxy.
  - XML first with no AI.
  - The user always confirms.
  - Haiku by default.
  - No document storage.
- **Disagreed, then resolved:**
  - *Parse the photo on device (ML Kit OCR) and send only text?* The architect wanted it for
    privacy; the tech lead objected that layout matters for totals and on-device OCR of
    Spanish invoices is weak. **Resolved:** send the downscaled image with EXIF stripped and
    keep the OCR idea as a later privacy option.
  - *Should the AI decide deductibility?* The PM wanted full AI answers; security and the CPA
    rule disagreed. **Resolved:** rules decide, and the AI only classifies and explains,
    citing the catalog basis.
- **Owner decisions needed:** §6.

## 6. Owner decisions needed

1. **Packages:** approve `github.com/anthropics/anthropic-sdk-go` (backend) and `image_picker`
   (mobile). Both are new third-party installs.
2. **Anthropic account:**
   - You create the Console organization and an API key, then set it as `ANTHROPIC_API_KEY`
     in your local env. Never paste it in chat.
   - Set a monthly spend limit.
   - Request Zero Data Retention.
   - Until the key exists, everything is built and tested with fakes.
3. **Quotas.** Recommended:
   - trial: 5 scans and 5 advice requests in total, in line with the 5+5 record caps;
   - paid: 100 scans and 100 advice requests per month.
4. **Models.** Recommended: Haiku 5.5 by default, with escalation to Sonnet 5.5 only on a
   failed validation. The alternative is Sonnet always: about 20× the cost, with a small
   accuracy gain.
5. **Order with CSF.** Recommended: AI-1 starts now, and the remaining CSF subtasks (spec,
   flag, SAT adapter, UI) fill gaps while AI PRs wait for review. Both stay behind flags.
6. **Privacy/legal:** OK to bump the aviso version with an "AI processing" clause drafted by
   us, pending your lawyer's review before production (Q10).

## 7. Owner decisions (2026-12-11)
- Plan approved. Packages `anthropic-sdk-go` and `image_picker` approved.
- Quotas: trial 10 scans + 10 advice in total; paid 300 scans + 300 advice per month
  (heavy-user cost about 15 MXN per month, M4 target raised to ≤ 15 MXN).
- Models: Haiku 5.5 by default, one escalation to Sonnet 5.5 on a failed validation.
- Order: AI first; the remaining CSF subtasks fill gaps while AI PRs wait for review.
- Billed-call cap (2026-12-12): 30 billed calls/day on trial, 100/day on paid, shared across
  scans and advice; failed calls count here but never against the success quota.
- Still pending from the owner: Anthropic Console account, API key in the local env (never in
  chat), spend limit, ZDR request; the lawyer's review of the AI clause before production.
