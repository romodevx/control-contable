# Runbook: AI-assisted capture (`module_aiassist`)

## Runtime memory

Set `GOMEMLIMIT` to about 80% of the container memory limit, leaving the remaining memory for
the Go runtime, database/network buffers and the operating system. Keep
`AI_MAX_CONCURRENT_DECODES` at 2 by default; tune it only alongside measured container memory
and image-decoding load. Each image is rejected before full decode if the estimated pixel
buffer exceeds 128 MiB, and the process semaphore bounds simultaneous decodes.

The estimate is about half the real decode cost: the largest accepted images allocate
250–300 MB each, so two concurrent decodes peak near 600 MB. Give the API container at least
1 GiB of memory (with `GOMEMLIMIT` ≈ 800 MiB) before enabling `module_aiassist`.

## Metering alerts

Create an alert on structured API logs where `event=ai_metering_failed` and severity is ERROR.
This means the provider may have processed a billable request but the usage ledger did not
record it. Investigate database health and RLS/transaction errors. Do not log or request
document contents, extracted values, prompts or provider responses during diagnosis.

## Consent copy

The Spanish first-scan notice is version `2026-12-v2`. It names Anthropic and possible limited
provider retention. It still awaits lawyer review before production; do not enable the module
in a shared environment before that review and the provider account/spend controls are complete.
