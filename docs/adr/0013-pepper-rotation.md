# ADR-0013: Pepper rotation for lookup hashes

| Field | Value |
|---|---|
| Status | **Proposed** |
| Date | 2026-12-09 |
| Related | [ADR-0012](0012-encryption-key-rotation.md) (encryption key rotation, re-seal job), story FU2 (key rotation hardening), #180 review note 5, [ADR-0004](0004-domain-unicode-normalization.md), [ADR-0011](0011-access-and-authorization.md), migrations `20261013130000_identity.sql`, `20261013150000_auth_service.sql`, `20261013190000_taxpayers.sql`, `20261021101000_reminders.sql`, `20261024100000_key_reseal.sql`, [key rotation runbook](../runbooks/key-rotation.md) |
| Owner | architect |

## Context

Three columns are keyed lookup hashes (`crypto.BlindIndex`, HMAC-SHA256 under a pepper, 32
bytes, checked by a size `CHECK`):

| Hash | Input | Uniqueness | Pepper setting | Plaintext available for a re-hash |
|---|---|---|---|---|
| `users.email_hash` | normalized email (`NewEmailIndex`) | `users_email_hash_key UNIQUE (email_hash)` | `AUTH_EMAIL_PEPPER` | `users.email_encrypted` |
| `taxpayers.rfc_hash` | user id (16 bytes) ‖ normalized RFC (`HashScoped`) | `taxpayers_user_rfc_hash_key UNIQUE (user_id, rfc_hash)` | `RFC_INDEX_PEPPER` | `taxpayers.rfc_encrypted` |
| `devices.token_hmac` | push token, verbatim (`NewTokenIndex`) | `devices_token_hmac_key UNIQUE (token_hmac)` | `PUSH_TOKEN_INDEX_PEPPER` | `devices.token_ciphertext` |

The email hash also keys tables that hold **no plaintext**:

- `trial_registry` (`email_hash` primary key, append-only, no FK to `users`): survives account
  deletion so delete-and-re-register cannot farm trials.
- `email_verifications` (`email_hash` primary key, expires within 1 hour) and
  `email_verification_failures` (24-hour window): short-lived.
- `email_verifications.code_hash = HMAC(code key, email_hash ‖ code)`: bound to the row's own
  `email_hash`.
- The definer row scope `auth_bind_email_hash` binds exactly one hash per transaction
  (`app.auth_email_hash`), and every `cc_auth_definer` policy compares against it.
- The auth rate-limit store (`ratelimitpg.NewStore`) derives its bucket key from
  `AUTH_EMAIL_PEPPER`.

An HMAC cannot be re-sealed (ADR-0012): rotating a pepper means recomputing each hash from the
plaintext. Migration `20261024100000_key_reseal.sql` already added `email_hash_version`,
`rfc_hash_version` and `token_hmac_version` (default `1`, `CHECK >= 1`, no runtime role may write
them) and `key_usage()` reports rows per hash version. What is missing, and what this ADR
decides, is how lookups keep working while rows sit on two peppers, and how the invariant
**"one row per plaintext (per scope), across all versions"** holds while they do. A `UNIQUE`
on the hash cannot enforce that by itself: the same email under pepper 1 and pepper 2 gives two
different hashes.

Non-functional requirements: no downtime and no unbounded migration (same as ADR-0012); login and
sign-up latency unchanged within noise (one extra HMAC, no extra round trip); rotation completes
without operator access to plaintext; a leaked pepper can be retired within one job cycle after
the rollout of the new one.

## Decision

### 1. Versioned peppers, version per row

- Each row keeps the existing `<hash>_version` column next to its hash. The hash bytes stay a
  bare 32-byte HMAC (no version prefix), so every size `CHECK` and definer argument check stays
  as it is.
- Each index has a **pepper ring** of at most two peppers, configured like ADR-0012 keyrings:
  `X_PEPPER` + `X_PEPPER_VERSION`, and optionally `X_PREVIOUS_PEPPER` +
  `X_PREVIOUS_PEPPER_VERSION` (for `X` in `AUTH_EMAIL`, `RFC_INDEX`, `PUSH_TOKEN_INDEX`; the
  version settings default to `1`). Versions in one ring must differ; pepper material must be
  pairwise distinct across all rings and keyrings. That check is an **implementation
  requirement** of this ADR: today `LoadResealKeys` compares only the RFC and email sealing keys,
  and configuration does not load previous peppers at all, so the FU2 distinctness work must be
  extended to every active and previous pepper. `Format`/`LogValue` stay redacted.
- **The write version lives in the database, not in configuration.** A new table
  `blind_index_versions (index_name text PRIMARY KEY, write_version smallint NOT NULL CHECK
  (write_version >= 1))` holds one row per index (`users.email_hash`, `taxpayers.rfc_hash`,
  `devices.token_hmac`), seeded at `1`. Configuration says which peppers an instance *has*; the
  database says which one every instance *writes*. This removes the rolling-deploy window in
  which two instances would write two versions (the race that makes option C unsafe).
- Reading the write version: SECURITY DEFINER `blind_index_write_version(index_name)` runs
  `SELECT write_version ... FOR SHARE` and returns it. It is the **first statement** of every
  transaction that inserts a hash or changes one. The shared row lock is held to commit.
  (`FOR SHARE`, not `FOR KEY SHARE`: an update of the non-key `write_version` column does not
  conflict with `FOR KEY SHARE`. The definer wrapper is needed because row locks require
  `UPDATE` privilege, which `cc_app` must not have on this table.)
- Changing it: SECURITY DEFINER `blind_index_activate(index_name, version)` (operator role only,
  never `cc_app` or `cc_worker`) updates the row under `SET LOCAL lock_timeout` so a long writer
  cannot stall the flip indefinitely; the operator retries.
- An instance whose ring lacks the database write version **fails closed** for writes on that
  index (HTTP 503 `problem+json`, alert) and keeps serving lookups for the versions it has.

### 2. Dual-version lookup

- Every lookup computes the hash under each configured version (at most two HMACs) and issues
  **one** statement matching `(hash_version, hash)` pairs, e.g.
  `WHERE (email_hash_version, email_hash) IN (($v_a, $h_a), ($v_b, $h_b))`. Matching the pair,
  not the hash alone, makes a cross-version HMAC collision irrelevant (it is ~2^-256 anyway).
  Order of preference when more than one row matches is the write version first, but under the
  invariant at most one row can match.
- The `cc_auth_definer` row scope binds the **set** of the email's hashes (at most two):
  `auth_bind_email_hash` accepts an array and the policies test membership. Every definer
  function that takes `p_email_hash bytea` gets an array form; the single-hash form is removed in
  the same migration (contract step, after the code ships).
- Login (`auth_lookup_credentials`), register/resend/verify (`email_verifications`), the failure
  counter and `trial_registry_check_and_insert` all look up both versions. Verify computes
  `code_hash` over the `email_hash` of the row it matched, not over the write-version hash.
- RFC: `(user_id, rfc_hash_version, rfc_hash)` pairs under the owner's RLS. Push token claim:
  `(token_hmac_version, token_hmac)` pairs in the existing claim policy (`device_claim_hmac()`
  binds the set).
- Timing: both HMACs are always computed and one query is always issued, so response time does
  not reveal which version matched.

### 3. Uniqueness across versions

The existing global unique constraints stay as they are (`UNIQUE (email_hash)`,
`UNIQUE (user_id, rfc_hash)`, `UNIQUE (token_hmac)`). They are strictly stronger than a
per-version `UNIQUE (version, hash)` and need no migration. Cross-version uniqueness comes from
three rules together:

1. **Lookup before insert in every configured version**, in the same transaction, after
   `blind_index_write_version`. A hit is the existing conflict error (`ErrRFCAlreadyRegistered`,
   the sign-up "already registered" path, the device claim path).
2. **Writes use only the database write version**, read under `FOR SHARE` (§1).
3. **The re-hash job rewrites a row in place** (same row id), never inserts one (§4).

Race analysis at the transaction isolation the code uses today (PostgreSQL default, **READ
COMMITTED**; no repository sets another level):

| Interleaving | Outcome |
|---|---|
| Two writers, same plaintext, same write version | Both compute the same hash; the second insert waits on the first's uncommitted index entry, then fails on the unique constraint. Independent of isolation level. |
| Writer A (version 1, holds `FOR SHARE`) vs flip to 2 vs writer B (version 2) | The flip's `UPDATE` waits for A to commit. B reads version 2 only after the flip commits, so after A committed; B's lookup statement takes a fresh snapshot (READ COMMITTED) and sees A's row under version 1: conflict. Two versions are never written concurrently. |
| Writer (version 2) vs re-hash of the existing row (1 to 2) | If the job has not committed, the writer's single lookup statement sees the row at version 1: conflict. If it has, it sees it at version 2: conflict. If the lookup somehow misses, the insert under version 2 collides with the job's version-2 entry on the unique index (waiting for the job to commit first). |
| Two re-hash workers on the same row | Row lock `FOR UPDATE` plus re-check of the version, as in ADR-0012: the second skips. |
| Writer under REPEATABLE READ (not used today) | If its snapshot predates the flip, its `FOR SHARE` on the updated version row raises a serialization failure (`40001`); the unit of work retries. Correct, at the cost of a retry. |
| Flip back (rollback, 2 to 1) | Symmetric to the flip forward. |

A re-hash that hits the unique constraint means the invariant was already broken by data that
predates this ADR (two rows for one plaintext). The job counts it as `conflict`, leaves the row
untouched, and the operator resolves it (it blocks retiring the old pepper, like `unreadable`).

`trial_registry` keeps its primary key on `email_hash` and gains `email_hash_version`
(`smallint NOT NULL DEFAULT 1`, constant default, no table rewrite).
`trial_registry_check_and_insert` takes the set of hashes, returns `false` if any version is
present, and otherwise inserts under the write version (primary key plus rule 2 serialize
concurrent first trials as today).

### 4. Re-hash job (reuses the ADR-0012 re-seal machinery)

- New worker targets in the `keyrotation` use case, beside the re-seal targets:
  `users.email_hash`, `taxpayers.rfc_hash` (archived included), `devices.token_hmac`. Same
  schedule, run timeout, page size (200), page cap (50 per column per run), keyset pagination,
  persisted progress cursor from FU2 (a hint; the version column is the checkpoint), and the same
  count-only logs (`pepper rehash column`, `key usage`).
- Pending rows: SECURITY DEFINER `rehash_pending_users/taxpayers/devices(after, limit)` return
  ids and owner ids where `<hash>_version <> write_version`. Owned by the FU2 dedicated definer
  role, never return hashes or ciphertext.
- Per row, in the owner's unit of work under RLS: `blind_index_write_version` (`FOR SHARE`), lock
  the row `FOR UPDATE`, re-check the version, open the ciphertext with the ADR-0012 keyring,
  normalize exactly as `BlindIndex` does today (ADR-0004 rules live in one function, shared),
  compute the hash under the write-version pepper, update hash and version together, zero the
  plaintext. Outcomes: `rehashed`, `unreadable` (ciphertext cannot be opened or frame unreadable;
  left untouched), `conflict` (unique violation; left untouched).
- Users only, same transaction: if `trial_registry` holds the user's email under any configured
  version other than the write version, insert the write-version hash (`ON CONFLICT DO
  NOTHING`). This also runs after a flip back (§6), so live accounts are re-keyed either way. The old trial row stays until
  the old pepper is retired (§5).
- `cc_worker` gets `UPDATE (email_hash, email_hash_version)`, `UPDATE (rfc_hash,
  rfc_hash_version)`, `UPDATE (token_hmac, token_hmac_version)` and `INSERT` on `trial_registry`
  through the same per-user policies ADR-0012 uses; nothing else. The worker loads the email and
  RFC keyrings and both peppers of each ring only when supplied, as `LoadResealKeys` does.
- The job never runs ahead of the flip: it targets the database write version, so with version
  1 active nothing is pending.
- Readiness metric: `key_usage()` rows per hash version (already shipped) plus
  `rows_on_old_pepper`, `unreadable` and `conflict` per target.
- Short-lived tables are **not** re-hashed: `email_verifications` (1 hour) and
  `email_verification_failures` (24 hours) drain while both peppers stay configured.

### 5. Rollout phases

0. **Enablement (one-time, before the first rotation; no behavior change):** migration adds
   `blind_index_versions` (seeded `1`), the definer functions, `trial_registry.email_hash_version`,
   array forms of the auth definer functions and the `cc_worker` grants; code reads the write
   version, does dual-version lookups, and ships the re-hash targets. The rate-limit store gets
   its own secret (`AUTH_RATE_LIMIT_KEY`) instead of deriving from `AUTH_EMAIL_PEPPER`, so a
   pepper flip does not reset rate-limit buckets; the one-time reset at this change is accepted.
   The array-bound auth scope must not reuse settable session values to widen policies (the
   pattern removed from the re-seal in FU2-2 and still present in `devices_claim_*`): phase 0
   gives the functions that bind hash sets a dedicated definer role whose policies are gated on
   the role itself.
1. **Phase A, distribute:** every API and worker instance gets the new pepper in the
   `X_PREVIOUS_PEPPER` slot ("also looks up"), version `n+1`. Writes stay on `n` (database).
2. **Phase B, flip:** after every instance reports both versions loaded (startup log, count
   only), the operator runs `blind_index_activate(index, n+1)`. No redeploy. Then swap the
   configuration slots at leisure (active `n+1`, previous `n`); slot order does not affect writes.
3. **Re-hash:** the worker runs until `rows_on_old_pepper = 0`, `unreadable = 0`, `conflict = 0`
   for the index, and at least 24 hours have passed since the flip (short-lived tables drained).
4. **Phase C, retire:** before removing a pepper, count `trial_registry` rows on that version
   that have no write-version twin (orphans of accounts deleted since they were written; the job
   cannot re-hash them without plaintext). Zero, or the owner **explicitly accepts** that those
   emails can obtain a second trial, is a gate recorded in the rotation log. Then remove the
   pepper from every instance. The orphans are now unmatchable; their deletion is a data deletion
   and needs owner approval; until then they are inert.

### 6. Rollback

- Before phase C: `blind_index_activate(index, n)` flips back; the job re-hashes rows back to
  `n` (symmetric, both peppers still configured). Trials started while `n+1` was the write
  version were recorded in `trial_registry` under `n+1`: the users job re-keys those of live
  accounts to `n` (§4), but accounts deleted in that window leave `n+1` orphans that cannot be
  re-hashed. Dropping pepper `n+1` is therefore subject to the same gate as phase C: zero `n+1`
  orphans, or explicit owner acceptance of the second-trial risk for them. Only then can
  configuration drop pepper `n+1`.
- After phase C: rows can only move back if pepper `n` is reintroduced. Operators keep the old
  pepper in the vault for the same rollback window as ADR-0012 keys.
- Code: once any row is at version 2, a binary from before phase 0 must not be redeployed (it
  would look up version-1 hashes only). The runbook states this.

## Big-O

- Lookup: two HMAC-SHA256 computations, O(L) in the input length, and one statement with two
  B-tree probes on the unique index: O(log n) each, so O(log n) time and O(1) space per lookup
  (n = rows in the table; for RFC the probe is on `(user_id, rfc_hash)`).
- Write: one `FOR SHARE` on a single-row table (O(1)), the lookup above, one insert O(log n).
- Flip: O(1) plus the wait for in-flight writers.
- Re-hash: O(N log n) over the N pending rows (one decrypt, one HMAC, one index update per row);
  each page is a keyset range scan, O(log n + page). Space O(page).

## Threat considerations

- **Pepper leak:** a leaked pepper alone is useless; with a database copy it allows dictionary
  attacks on emails and, scoped per user, on RFCs (structured, so a targeted search is
  feasible). Response: emergency rotation, compressing phases A and B into one deploy window
  (distribute, then flip immediately), raise the job cadence for the duration, retire the leaked
  pepper as soon as readiness reaches zero, and request owner approval to delete old-version
  `trial_registry` orphans (they stay dictionary targets under the leaked pepper). Rows left
  `unreadable` lose email login until support re-links them; that is the price of retiring a
  leaked pepper early. If key material may also have leaked, rotate the ADR-0012 keys in the
  same window.
- **Copies that already exist:** rotation protects the live database only. Backups, PITR
  archives, replicas and exports taken before the rotation keep the old hashes and stay
  dictionary targets under the leaked pepper until they age out. The leak response includes
  reviewing their retention and access, and shortening it when the owner approves.
- **RFC dictionary size:** RFCs are structured (name initials, birth date, homoclave), so with a
  leaked pepper and a database copy a per-user RFC dictionary is close to exhaustive. Treat an
  `rfc_hash` leak as an RFC disclosure, not as a hardening loss.
- **Tampering with the write version:** only the operator role may execute
  `blind_index_activate`; `cc_app` and `cc_worker` can only read it through the definer. A forced
  flip to a version no instance has makes writes fail closed, not corrupt data.
- **Denial of service:** a long-running writer delays the flip; `lock_timeout` bounds the flip.
  Shared row locks on one row per index are cheap at our write volume (sign-ups and taxpayer
  edits); revisit with measurements if write volume grows by orders of magnitude.
- **Disclosure:** logs carry counts only; definer functions never return hashes; both peppers are
  in memory during a rotation and redacted by `Format`/`LogValue`.
- **Trial farming:** an account deleted before a rotation (or during a rotation that is rolled
  back), whose trial row is on a retired pepper, can obtain a second trial. Retiring a pepper
  with such orphans requires the owner's explicit acceptance (§5 phase C, §6). Accepted (narrow, one rotation); the alternative of keeping
  old peppers forever contradicts the leak response.

## Consequences

- The first rotation needs phase 0 (one migration, one deploy). Later rotations need no
  migration: configuration plus one database call plus the job.
- Every writer of a lookup hash pays one extra statement (`blind_index_write_version`) and holds
  a shared lock until commit. Every lookup pays one extra HMAC.
- The auth definer surface changes from one bound hash to a bound set; its RLS tests must cover
  both versions and a cross-version miss.
- `email_verification_failures` counts per version: a user mid-window at the flip keeps the old
  counter, looked up as long as both peppers exist, so no free reset.
- Tests required at implementation: the race table above as integration tests (two connections,
  real PostgreSQL), flag ON/OFF unaffected, `conflict` and `unreadable` paths, fail-closed write
  on a missing version, and rollback (flip back) end to end.

## Alternatives considered

- **A. Version column, database-held write version, dual lookup, in-place re-hash (chosen):**
  reuses the version columns and the re-seal machinery, no per-rotation migration, uniqueness
  holds by construction with a race argument that does not depend on deploy timing. Cost: a
  shared lock per write and an array-bound auth scope.
- **B. Shadow column per rotation (`email_hash_next` with its own `UNIQUE`, written by every
  writer, filled by the job, then swapped):** uniqueness enforced purely by constraints, no lock
  argument. Rejected: two expand/contract migrations and grant changes on every rotation, double
  writes, and old instances that do not know the new pepper still need special handling.
- **C. Configuration-only flip (the active slot decides the write version) with dual lookup:**
  simplest, mirrors ADR-0012. Rejected: during the rolling deploy one instance writes version 1
  and another version 2 for the same plaintext; both lookups can miss each other's uncommitted
  row and two distinct hashes pass the unique constraint. Closing it needs an advisory lock on a
  version-independent key in every writer, which is option A's lock without its single source of
  truth.
- **D. Per-version unique constraint `(version, hash)`:** weaker than the existing global
  constraint and does not address cross-version duplicates; rejected.
- **E. Version prefix inside the hash bytes:** breaks the 32-byte `CHECK`s and every definer
  argument check, duplicates the version column; rejected.
- **F. Lazy re-hash on login or use only:** inactive rows never move, so the old pepper never
  retires; rejected as the mechanism (could be added later as an optimization; YAGNI).
- **G. One offline migration that re-hashes everything:** needs plaintext in migration code and
  an unbounded, blocking deploy step; rejected for the same reasons as in ADR-0012.
