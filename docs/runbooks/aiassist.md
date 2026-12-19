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

## Startup provider key alert

In `staging` and `production`, a missing `ANTHROPIC_API_KEY` logs an ERROR with
`event=ai_provider_key_missing` while `module_aiassist` is available to enable. Alert on this
event and restore the secret before enabling the module. `dev` and local/test environments log
WARN. Requests continue to return the existing 503 while the provider key is absent.

## Provider circuit breaker

`AI_CIRCUIT_FAILURE_THRESHOLD` sets consecutive provider failures before calls are stopped
(default `5`). `AI_CIRCUIT_COOLDOWN` sets the open interval (default `1m`, Go duration syntax).
After the cooldown one request probes the provider; success closes the circuit and failure opens
it again. Requests refused by the open circuit receive the existing 503. Adjust these values
through the Cloud Run service configuration and monitor `ai_provider_key_missing` and
`ai_metering_failed` logs during rollout.

## Rotate `ANTHROPIC_API_KEY` (Cloud Run)

Store the key as a Secret Manager secret and grant the Cloud Run runtime service account
`roles/secretmanager.secretAccessor` on that secret. Configure the Cloud Run revision to expose
the secret as `ANTHROPIC_API_KEY` (pin a secret version for controlled rollout). Add a new
Secret Manager version, deploy a revision referencing that version, verify startup has no
`ai_provider_key_missing` event and that a consented advice request succeeds, then disable the
old secret version after the revision is healthy. Never put the secret in deployment logs or
command output. If the rollout fails, route traffic back to the previous revision and restore
its secret version reference.

## Consent copy

The Spanish first-scan notice is version `2026-12-v2`. It names Anthropic and possible limited
provider retention. It still awaits lawyer review before production; do not enable the module
in a shared environment before that review and the provider account/spend controls are complete.
