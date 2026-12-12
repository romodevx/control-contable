# ADR-0015 — LLM provider and integration

| Field | Value |
|---|---|
| Status | **Proposed** |
| Date | 2026-12-11 |
| Related | [PLAN-ai-assisted-capture.md](../project-specs/PLAN-ai-assisted-capture.md), [DEBATE-AI.md](../project-specs/DEBATE-AI.md), [MODULE-aiassist.md](../project-specs/MODULE-aiassist.md) |
| Owner | architect |

## Context

AI-assisted capture sends invoice images or PDFs to a provider to prefill editable forms.
Invoices contain personal and third-party tax data. CFDI XML can be parsed deterministically
without a provider call. Deductibility advice must be based on the expense catalog, not model
judgment. The model and provider must remain replaceable behind a domain port.

## Decision

- Use Anthropic Claude through a server-side Go proxy and the official
  `github.com/anthropics/anthropic-sdk-go`. The domain depends on a provider port, not the SDK.
- The API key is server-only, loaded from `ANTHROPIC_API_KEY` in the runtime environment or
  secret store. Select models from `AI_EXTRACT_MODEL` and `AI_ESCALATION_MODEL`, defaulting to
  `claude-haiku-5-5` and `claude-sonnet-5-5` respectively.
- Use Haiku 5.5 by default with low effort for extraction. After a validation failure, allow
  exactly one escalation to Sonnet 5.5. Do not retry/escalate more than once.
- Request structured output constrained by JSON schema and catalog enums. Give the model no
  tools. Treat every model result as untrusted input and validate it server-side before return.
- Parse CFDI XML locally; it invokes no model and uses no AI quota. Never store or log document
  bytes, prompts, extracted values or model response content.
- On device, strip EXIF and downscale images to 1568 px long edge before upload.
- Request Zero Data Retention (ZDR) from Anthropic. Documents are processed by a US provider;
  disclose this and obtain recorded consent before processing. The account, spend limit and
  ZDR request remain owner actions.

## Alternatives considered

| Option | Decision |
|---|---|
| On-device ML Kit OCR, send extracted text | Rejected for this release: invoice layout affects totals and OCR quality on Spanish invoices is weak. Retain as a future privacy option. |
| Sonnet for every extraction | Rejected: about 20× cost for small accuracy gain; one escalation covers validation failures. |
| Call Anthropic from mobile with embedded key | Rejected: exposes provider credentials and bypasses server authorization, quotas and validation. |
| Other hosted LLM providers | Not selected: owner chose Claude; provider port keeps a later swap possible. |
| Store images or extracted values for debugging | Rejected: sensitive invoice data must not persist in this feature. |

## Consequences

- User documents cross to the US for processing, requiring a privacy notice update, consent,
  owner ZDR request and lawyer review before production.
- Failures leave manual entry available and do not consume quota; no content is available for
  later debugging. Use synthetic evaluation fixtures and metadata-only metrics.
- Pin and review SDK versions. Keep model IDs configurable and use fakes in tests until the
  owner provisions credentials.
- Estimated cost from PLAN §2.7: about 1.6k image tokens, 2k prompt tokens (mostly cached),
  and 0.4k output tokens per scan, approximately $0.0005 (0.01 MXN). At 10% escalation to
  Sonnet, average is about $0.0015 per scan. A heavy user at 300 scans plus 300 advice requests
  is estimated at about 15 MXN/month; actual advice cost remains an estimate to validate with
  usage telemetry. Target is ≤ 15 MXN per active user/month at p95.
