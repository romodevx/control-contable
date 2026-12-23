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

Terraform creates the log alert "AI usage metering failed" (CRITICAL) on
`jsonPayload.event="ai_metering_failed"` in the API's logs when `ai_enabled = true`
(`infra/gcp/modules/app/monitoring.tf`; see [Enable AI](#enable-ai-in-an-environment)).
It means the provider may have processed a billable request but the usage ledger did not
record it. Investigate database health and RLS/transaction errors. Do not log or request
document contents, extracted values, prompts or provider responses during diagnosis.

## Startup provider key alert

A missing `ANTHROPIC_API_KEY` logs `event=ai_provider_key_missing` on every API start. Its
level follows intent (PR-2): ERROR in `staging` and `production` only when AI is intended,
that is `module_aiassist` is ON at startup or `AI_PROVIDER_REQUIRED=true` (Terraform sets it
on the API whenever `ai_enabled = true`); the line carries `ai_intended=true`. Otherwise
(`ai_enabled = false`, the default) it is INFO and needs no action. Terraform creates its
alert only when `ai_enabled = true`, where a missing key is a real fault: add the secret
version and roll a new revision before enabling the module. `dev` and local/test
environments log WARN when AI is intended. Requests continue to return the existing 503 while the provider key is absent.

## Provider circuit breaker

`AI_CIRCUIT_FAILURE_THRESHOLD` sets consecutive provider failures before calls are stopped
(default `5`). `AI_CIRCUIT_COOLDOWN` sets the open interval (default `1m`, Go duration syntax).
After the cooldown one request probes the provider; success closes the circuit and failure opens
it again. Requests refused by the open circuit receive the existing 503. Adjust these values
through the Cloud Run service configuration and monitor `ai_provider_key_missing` and
`ai_metering_failed` logs during rollout.

## Rotate `ANTHROPIC_API_KEY` (Cloud Run)

Terraform declares the secret `kt-<env>-anthropic-api-key` (container only, never valued by
Terraform), grants `roles/secretmanager.secretAccessor` to the API service account only (the
worker never calls Anthropic), and, when `ai_enabled = true`, exposes it to the API as
`ANTHROPIC_API_KEY` at version `latest`, resolved when an instance starts.

1. Create the new key in the Anthropic Console (same workspace, same spend limit).
2. Add it as a new version with the stdin command of [Enable AI](#enable-ai-in-an-environment)
   step 2.
3. Roll a new API revision: re-run the `deploy` workflow for the SHA already serving.
4. Verify the new revision logged no `ai_provider_key_missing` and a consented advice
   request on the test account succeeds.
5. Disable the old version (`gcloud secrets versions disable <n> --secret kt-<env>-anthropic-api-key --project <project-id>`),
   then revoke the old key in the Anthropic Console.

Never put the key in deployment logs or command output. Rollback: re-enable the old version
(`gcloud secrets versions enable <n> …`), disable the new one and roll a revision again.

## Daily cost ceilings

`AI_USER_DAILY_COST_CAP_MICRO_USD` defaults to `500000` ($0.50 per user per
America/Mexico_City day). `AI_GLOBAL_DAILY_COST_CAP_MICRO_USD` defaults to
`20000000` ($20 per day across all users). Both values are positive integer
micro-USD; zero is rejected at startup.

Cross-user spend is read from `ai_daily_spend`, a global rollup containing only the Mexico
City calendar date and integer micro-USD total. An `ai_usage` insert adds its positive cost
through a `kt_owner` trigger. Zero-cost rows are skipped. Later account deletion or purging
of an `ai_usage` row does not subtract spend: the provider charge already happened. The
application role can inspect the aggregate but cannot modify it. To inspect the latest days:

```sql
SELECT * FROM ai_daily_spend ORDER BY day DESC LIMIT 7;
```

The aggregate starts at zero when its migration is applied. Today's global spend from before
that deployment is not counted, so the global ceiling can temporarily undercount on deploy
day. A database down→up also discards the aggregate and starts it at zero again. There is no
backfill: `kt_owner` cannot read `ai_usage` while its FORCE RLS policy is active.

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

To raise either application cap, set `ai_settings.user_daily_cost_cap_micro_usd` or
`global_daily_cost_cap_micro_usd` in the environment's `terraform.tfvars`, plan and apply
(owner approval), then roll a revision (Terraform's revision gets no traffic until the next
deploy). Terraform refuses a global cap below the user cap. Raising the
global cap requires owner review of the expected daily spend. The separate Anthropic
Console monthly spend limit is still an owner action and must be set before enabling
`module_aiassist` in a shared environment.

## Consent copy

The Spanish first-scan notice is version `2026-12-v2`. It names Anthropic and possible limited
provider retention. It still awaits lawyer review before production; do not enable the module
in a shared environment before that review and the provider account/spend controls are complete.

## Enable AI in an environment

Staging first, then production. Every step that changes the environment needs the owner's
yes. `module_aiassist` stays OFF throughout; it is turned on per account at the end.

Preconditions: API memory at least 1 GiB (the Terraform default); for production, the lawyer
review of the consent copy above is done.

1. **Anthropic Console (owner).** Use a separate workspace and API key per environment. Set a
   monthly spend limit on that workspace sized to the global cap (default $20/day, so at most
   about $620/month; lower it for staging). Ask Anthropic for Zero Data Retention on the
   account if it is available to it, and record the answer in the change log.
2. **Add the key as a secret version.** Read it from stdin so it never appears on a command
   line, in shell history, or on screen:

   ```sh
   P=<project-id>; E=kt-<env>
   read -rs AK               # paste the key, press Enter; nothing is echoed or saved to history
   printf '%s' "$AK" | gcloud secrets versions add "$E-anthropic-api-key" --data-file=- --project "$P"
   unset AK
   ```

   `printf` is a shell builtin, so the key is not in the process list either. Check that a
   version exists without printing it:
   `gcloud secrets versions list "$E-anthropic-api-key" --project "$P"`.
3. **Terraform (owner approval).** In `infra/gcp/envs/<env>/terraform.tfvars` set
   `ai_enabled = true` and any `ai_settings` overrides (defaults equal the backend defaults),
   then `terraform plan`. Expect only: the API service template gains `ANTHROPIC_API_KEY`
   (secret reference) and the `AI_*` env, plus four alert policies. Apply.
4. **Deploy.** Re-run the `deploy` workflow for the SHA already serving (staging: dispatch
   from `dev` with that `image_tag`; production: from `main`, owner approval). The revision
   Terraform created gets no traffic; the deploy rolls a smoked revision with the new
   configuration. The startup logs must not contain `ai_provider_key_missing`.
5. **Flag ON, test account first.** Module flags are environment-wide today: `cmd/flags`
   only has `enable`/`disable <module_key>`, with no per-account targeting (follow-up in
   `FOLLOW-UPS.md`). So:
   - **Staging** is the test bed: `flags enable module_aiassist` (as `kt_owner`), then run one
     scan and one advice request with an internal test account and check
     `SELECT * FROM ai_daily_spend ORDER BY day DESC LIMIT 1;` moved.
   - **Production**, until per-account targeting exists: include a low
     `ai_settings.global_daily_cost_cap_micro_usd` (for example `2000000`, $2/day) in the
     same Terraform apply that sets `ai_enabled = true`, before deploying the revision.
     Enable the flag in a watched window, verify with the owner's own test account, and
     raise the cap only after a clean day.
6. **Watch.** Terraform creates these log-match alerts on the API's logs (owner email
   channel when `alert_email` is set):

   | Event (`jsonPayload.event`) | Severity | Meaning |
   |---|---|---|
   | `ai_global_cost_cap_reached` | CRITICAL | every AI call refused until local midnight |
   | `ai_metering_failed` | CRITICAL | a billable call may be missing from the ledger |
   | `ai_circuit_opened` | WARNING | consecutive provider failures; calls answer 503 |
   | `ai_provider_key_missing` | ERROR | AI wired but the API started without a key; nearly unreachable with `ai_enabled = true` because Cloud Run rejects a revision if the secret has no version |

   Ad-hoc query in Cloud Logging:
   `resource.type="cloud_run_revision" AND resource.labels.service_name="kt-<env>-api" AND jsonPayload.event=~"^ai_"`.

**Turn it off.** Fastest: `module_aiassist` OFF (no AI call is made). To unwire the key, set
`ai_enabled = false`, apply, and re-run the deploy; then disable the secret version.

> **Key rotation:** Cloud Run reads the `latest` secret version when an instance starts. After adding a new version, roll a new revision and wait until every old instance is replaced before disabling the old version and revoking the old key in the Anthropic Console.
