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

## Daily cost ceilings

`AI_USER_DAILY_COST_CAP_MICRO_USD` defaults to `500000` ($0.50 per user per
America/Mexico_City day). `AI_GLOBAL_DAILY_COST_CAP_MICRO_USD` defaults to
`20000000` ($20 per day across all users). Both values are positive integer
micro-USD; zero is rejected at startup.

Cross-user spend is read from `ai_daily_spend`, a global rollup containing only the Mexico
City calendar date and integer micro-USD total. An `ai_usage` insert adds its positive cost
through a `cc_owner` trigger. Zero-cost rows are skipped. Later account deletion or purging
of an `ai_usage` row does not subtract spend: the provider charge already happened. The
application role can inspect the aggregate but cannot modify it. To inspect the latest days:

```sql
SELECT * FROM ai_daily_spend ORDER BY day DESC LIMIT 7;
```

The aggregate starts at zero when its migration is applied. Today's global spend from before
that deployment is not counted, so the global ceiling can temporarily undercount on deploy
day. A database down→up also discards the aggregate and starts it at zero again. There is no
backfill: `cc_owner` cannot read `ai_usage` while its FORCE RLS policy is active.

Before a billed provider call, the API adds today's metered `cost_micro_usd` to a
reservation and refuses the call if that sum would exceed either cap. The reservation
uses a conservative 100,000 input-token estimate charged at the higher of normal-input
or cache-write price, plus the configured maximum output of 1,024 tokens. Extraction
reserves both the configured primary and escalation models because a document may need
the escalation attempt. Both extraction attempts are reserved up front. With the default
price table, that is 273,252 micro-USD per extraction (13,012 for Haiku plus 260,240 for
Sonnet) and 13,012 micro-USD per advice classification. The input estimate is an
operational bound for the accepted document/context sizes, not a provider quote; update
the estimate if those limits change.

A user ceiling answers `429 rate_limited` with `Retry-After` until the next local
midnight. The shared global ceiling answers `503 upstream_unavailable`; logs include
`event=ai_global_cost_cap_reached` at WARN with `severity=ERROR`, and contain no user or
document data. Rules-only advice and deterministic XML import do not use AI and are not
subject to these cost ceilings.

To raise either application cap, update the corresponding environment variable in the
runtime secret/configuration store and restart or roll the API instances. Raising the
global cap requires owner review of the expected daily spend. The separate Anthropic
Console monthly spend limit is still an owner action and must be set before enabling
`module_aiassist` in a shared environment.

## Consent copy

The Spanish first-scan notice is version `2026-12-v2`. It names Anthropic and possible limited
provider retention. It still awaits lawyer review before production; do not enable the module
in a shared environment before that review and the provider account/spend controls are complete.
