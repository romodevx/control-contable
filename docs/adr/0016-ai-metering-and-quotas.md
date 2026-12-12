# ADR-0016 — AI metering and quotas

| Field | Value |
|---|---|
| Status | **Proposed** |
| Date | 2026-12-11 |
| Related | [PLAN-ai-assisted-capture.md](../project-specs/PLAN-ai-assisted-capture.md) §§2.3, 2.7, [MODULE-aiassist.md](../project-specs/MODULE-aiassist.md), [ADR-0005](0005-rate-limits-in-postgres.md) |
| Owner | architect |

## Context

AI calls have provider cost and per-user limits. A successful response should consume quota,
while provider errors and unreadable documents should not punish users. Concurrent requests
must not pass the same remaining quota. Documents and extracted values are too sensitive to
retain in usage accounting.

## Decision

- Record metadata-only usage in `ai_usage`: user, operation kind, model, token counts,
  cache-read tokens, cost in micro-USD, outcome, request id and timestamp. No taxpayer link:
  quota is per user, and a taxpayer foreign key would have to cascade (account-deletion
  guard), so deleting a taxpayer would reset the quota.
- Partial index `(user_id, kind, created_at) WHERE outcome = 'ok'` serves the quota count. Store no document content,
  prompts, extracted values or model response.
- Trial quota is 10 successful scans and 10 successful advice requests in total over the
  trial. Paid quota is 300 successful scans and 300 successful advice requests per calendar
  month in `America/Mexico_City`. The two operation kinds have independent counters. XML import
  is deterministic and does not consume quota.
- Only `outcome = ok` counts toward success quota. For the separate billed daily cap, count
  calls with positive input or output token usage; zero-token failures (missing key, provider
  outage before usage) are excluded. Quota response includes used, limit and reset time.
- AI-2.2/AI-3.2 must add a separate per-user billed-call budget that counts every call with
  reported token usage regardless of outcome, plus a per-minute limit. Zero-token failures do
  not count because no provider usage was reported. This spend-abuse cap complements the
  `ok`-only success quota; it does not charge failed attempts against the user's success
  allowance. Owner decision (2026-12-12): 30 billed calls/day
  for trial and 100/day for paid, shared across kinds, Mexico City day; per-minute default 6.
- Acquire `pg_advisory_xact_lock` keyed by user for the pre-provider quota check. Record the
  outcome in a separate transaction after the provider call, without recounting or acquiring a
  second lock. Record uses a bounded non-cancelable context so disconnects do not lose usage;
  metering failures are fail-open and reported with an ERROR log.
- AI-2.2 must apply a per-user AI rate limit of at most 2 concurrent/burst requests on
  extraction and advice endpoints using `platform/ratelimit` from ADR-0005. This bounds
  in-flight quota overshoot. Denied requests return 429 with `Retry-After`.
- Configure a provider monthly spend limit and alert when 80% of monthly budget is reached.
  The owner must set the Console spend limit and alert budget before production use.
- The check-then-act daily cap may overshoot by at most
  `application instances × AI_MAX_INFLIGHT_PER_USER × 2 calls`, because one extraction can
  make a primary call and one escalation. The configured provider spend limit is the global
  backstop for this bounded race.
- A provider error releases the request's idempotency key. Retrying with the same client key
  can therefore make and bill another call; the per-user daily cap bounds retries.
- `ai_usage` has RLS ENABLE + FORCE, user-scoped policies, and the partial quota index `(user_id, kind, created_at) WHERE outcome = 'ok'`.

## Alternatives considered

| Option | Decision |
|---|---|
| Count every attempt, including failures | Rejected: users would spend quota on provider outages or unreadable documents. Rate limiting and provider spend controls bound abuse. |
| Redis counter | Rejected: no Redis platform dependency; PostgreSQL transaction and advisory lock serialize the pre-provider quota check. |
| RevenueCat-side metering | Rejected: RevenueCat owns subscription entitlements, not operation-level usage; it cannot atomically serialize per-user calls with this ledger. |

## Consequences

- Every successful AI operation incurs a transaction, count query and ledger insert. The
  advisory lock makes a user's requests sequential during this short quota section.
- Metadata supports usage, cost, escalation and failure metrics without retaining invoice
  contents. Cost estimates depend on provider token accounting and should be compared with
  actual usage.
- Trial quotas are lifetime totals while paid quotas reset monthly; implementation must use
  entitlement state and Mexico City calendar boundaries consistently.

## Amendment — provider call and transaction boundary (AI-1.4)

The provider call must not hold a database transaction open. The quota use case therefore
acquires the per-user advisory lock, counts successful rows, and commits a short preflight
transaction before calling the provider. After the call it starts a second short transaction
and appends the outcome metadata without recounting or acquiring another lock. A successful result is
recorded as `ok` even if another already-in-flight request used the final slot: the caller has
received that result and metering must reflect it. Failures are recorded with their non-`ok`
outcome and do not consume quota. This permits a successful overshoot equal to the number of
requests already in flight for that user; for trial this overshoot is permanent because the
count is lifetime. AI-2.2's per-user AI rate limit (at most 2 concurrent/burst requests on
extraction and advice) bounds that concurrency. If recording fails, provider usage and error
are still returned, and the metering failure is logged at ERROR. The record transaction uses
a bounded non-cancelable context. No transaction or advisory lock spans provider latency.

The preflight count takes O(log n + k) index work, where n is the
ledger size and k is the number of successful rows in the selected user/kind/window (the
partial `(user_id, kind, created_at)` index), plus O(1) lock acquisition. The two counters are
read independently; there is no scan over other users' rows. Repository space is O(1).
