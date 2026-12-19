# Legal grounding k6 checks

The scripts exercise the registered advice and activity-suggestion routes. They require a
dedicated local or staging test account, a taxpayer with a test regime, AI consent, and both
`module_aiassist` and `module_legalgrounding` enabled. Never use production credentials or a
production taxpayer.

Run each script from the repository root after starting the API and its configured provider
stub:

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

**Provider limitation:** the API currently has no runtime fake-provider switch. Its only fake
AI providers are test fakes injected by Go tests. `AI_BASE_URL` is configurable but it is not a
fake-provider selector and must not be pointed at an unverified endpoint. The scripts require
localhost plus `K6_PROVIDER_MODE=fake` as a self-check, but that variable does not configure the
API. The API also requires a provider key before issuing calls. The scripts do not start a
provider stub and cannot be run safely until the API is wired to an isolated fake provider; do
not supply a real Anthropic key. They were not run.
