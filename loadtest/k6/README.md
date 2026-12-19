# Legal grounding k6 checks

The scripts exercise the registered advice and activity-suggestion routes. They run locally
only (the scripts accept only a `localhost` or `127.0.0.1` base URL) and require a dedicated
local test account, a taxpayer with a test regime, AI consent, and both
`module_aiassist` and `module_legalgrounding` enabled. Never use production credentials or a
production taxpayer.

Run the API locally with the deterministic fake provider, then run each script from the
repository root. No Anthropic key is needed:

```sh
AI_PROVIDER=fake make -C backend api
```

In another terminal, run:

```sh
K6_BASE_URL=http://127.0.0.1:3000 K6_PROVIDER_MODE=fake \
K6_BEARER_TOKEN=<test-access-token> \
K6_TAXPAYER_ID=<test-taxpayer-id> \
k6 run loadtest/k6/getDeductibilityAdvice.js

K6_BASE_URL=http://127.0.0.1:3000 K6_PROVIDER_MODE=fake \
K6_BEARER_TOKEN=<test-access-token> \
k6 run loadtest/k6/suggestEconomicActivities.js
```

Set `K6_VUS` and `K6_DURATION` to adjust load. Targets are advice p95 ≤ 5 s, suggestion p95 ≤
4 s, and HTTP error rate < 1%.

`AI_PROVIDER=fake` is accepted only with `APP_ENV=dev`; startup rejects it in staging and
production. The k6 scripts still require `K6_PROVIDER_MODE=fake` as a self-check. Terraform
under `infra/gcp/` does not set `AI_PROVIDER`, so shared deployments keep the default Anthropic
provider. The fake provider returns deterministic placeholder responses and makes no network
calls; use it only for local development and load testing.
