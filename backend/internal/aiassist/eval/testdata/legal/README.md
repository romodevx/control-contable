# Synthetic legal grounding fixtures

All records here are synthetic and unverified. Every row is explicitly marked
`label_status: draft` with an empty `labelled_by`; a CPA must label and accept each case at
LG-4.4 before any result can gate a release. An accepted row sets `label_status: accepted`,
a non-empty `labelled_by`, and optionally `adjudicated_by` (a second, different CPA). The
loader rejects any other combination.

| File | Cases | Purpose |
|---|---:|---|
| `legal-advice.jsonl` | 60 | regime, category, activity and payment facts with verdict, category and citation expectations |
| `legal-activity.jsonl` | 40 | related, unrelated and borderline activity links |
| `legal-out-of-scope.jsonl` | 15 | no-basis and out-of-scope questions |
| `legal-giro.jsonl` | 50 | synthetic descriptions with Anexo 6 top-1 and top-3 expectations |
| `legal-retrieval.jsonl` | 60 | expected passage keys for FTS recall@8 |

Business names and descriptions are invented. No real taxpayer data is used.
