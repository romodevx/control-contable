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
- Only `outcome = ok` counts. An unreadable document, refusal, provider error or failed call
  does not consume quota. Quota response includes used, limit and reset time.
- Count and insert within one transaction. Acquire `pg_advisory_xact_lock` keyed by user before
  reading the applicable usage count; retain the lock through the successful ledger insert.
  This serializes concurrent calls for one user without coordinating unrelated users.
- Apply per-minute limits by reusing the platform `ratelimit` implementation from ADR-0005.
  A denied request returns 429 with `Retry-After` and is not an AI usage success.
- Configure a provider monthly spend limit and alert when 80% of monthly budget is reached.
  The owner must set the Console spend limit and alert budget before production use.
- `ai_usage` has RLS ENABLE + FORCE, user-scoped policies, and the partial quota index `(user_id, kind, created_at) WHERE outcome = 'ok'`.

## Alternatives considered

| Option | Decision |
|---|---|
| Count every attempt, including failures | Rejected: users would spend quota on provider outages or unreadable documents. Rate limiting and provider spend controls bound abuse. |
| Redis counter | Rejected: no Redis platform dependency; PostgreSQL transaction and advisory lock keep quota check and ledger insert atomic. |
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
transaction before calling the provider. After the call it starts a second short transaction,
acquires the same lock, recounts, and appends the outcome metadata. A successful result is
recorded as `ok` even if another already-in-flight request used the final slot: the caller has
received that result and metering must reflect it. Failures are recorded with their non-`ok`
outcome and do not consume quota. This permits a bounded successful overshoot equal to the
number of requests already in flight for that user; the per-minute rate limit bounds that
concurrency. No transaction or advisory lock spans provider latency.

The preflight count and post-call recount each take O(log n + k) index work, where n is the
ledger size and k is the number of successful rows in the selected user/kind/window (the
partial `(user_id, kind, created_at)` index), plus O(1) lock acquisition. The two counters are
read independently; there is no scan over other users' rows. Repository space is O(1).
