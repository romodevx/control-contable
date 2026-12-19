# AI assisted capture evaluation

The evaluation set contains 30 deterministic, synthetic Mexican invoice and receipt documents. It uses fictional names, fixed synthetic RFC values and UUIDs generated from a fixed seed. The generated image and truth fixtures are committed under `backend/internal/aiassist/eval/testdata/`; they contain no customer documents or credentials.

From `backend/`, preview the exact case list and an upper bound on tokens and price:

```sh
go run ./cmd/aieval -dry-run
```

To run against Anthropic, obtain the owner's approval for that evaluation run, then set `ANTHROPIC_API_KEY` and run:

```sh
ANTHROPIC_API_KEY=... go run ./cmd/aieval
```

This makes real API calls and spends real money. The default set is about 30 documents at the configured Haiku price. Every live evaluation needs the owner's OK. The optional `-escalation` flag also retries documents whose first extraction has validation failures using `AI_ESCALATION_MODEL`, increasing the possible cost. `-model`, `-dir`, and `-limit` select the model, fixture directory, and maximum number of cases. The runner prints case IDs, usage, cost, latency, field accuracy and null recall; it never prints document content or the API key.

Regenerate fixtures from `backend/` with:

```sh
go generate ./internal/aiassist/eval/gen
```

The fixed seed is recorded in the `go:generate` directive. Change the seed explicitly with the generator command only when intentionally replacing the evaluation set.

## Acceptance targets

- At least 95% exact accuracy for RFC, CFDI UUID and total on clean CFDI-like cases.
- At least 85% exact accuracy for RFC, CFDI UUID and total on photo-like cases.
- Names compare case-insensitively after whitespace normalization. Dates, payment method, RFC, UUID and centavo amounts compare exactly. Null recall measures expected missing values the extraction also leaves absent.

The targets are evaluation goals, not a reason to modify fixture truths to match model output. Withholdings, receipts without RFC/UUID, and boundary totals are included to expose weaknesses.

If a provider call fails and escalation is disabled, the runner scores that case using an empty
draft, marks its status as `error`, and records zero accuracy for every field in that case.

## Known limitations
- The renders print the payment method as the app enum (for example `CARD_CREDIT`), not the SAT
  form (`04 Tarjeta de crédito`), so payment-method accuracy is optimistic. Follow-up: render SAT
  codes and descriptions.
- Fonts are a single bitmap face; real invoices vary in layout, logos and tables. Treat results as a
  regression baseline, not a production accuracy estimate.

The legal grounding modes (`-mode legal-advice|legal-activity|legal-giro|legal-retrieval`, two-flag `-live` guard) are documented in MODULE-aiassist.md §8.5. The model modes are a classifier-level surrogate (`"level": "classifier"`): they gate only category accuracy, activity-link accuracy and giro top-1/top-3, and report the end-to-end verdict and citation targets as `not_measured_at_classifier_level`. The Advisor-level run that measures those targets is LG-4.1b (FOLLOW-UPS).
