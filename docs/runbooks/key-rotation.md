# Runbook: encryption key rotation (`key_reseal`)

This runbook rotates one or more AES-256-GCM sealing keys and runs the worker's resumable
re-seal job. See [ADR-0012](../adr/0012-encryption-key-rotation.md) for the decision and
[ADR-0011](../adr/0011-access-and-authorization.md) for the authorization model.

| | |
|---|---|
| Owner | backend-sr (run), owner (approves the window and readiness) |
| Role | `cc_worker` for `key_reseal`; API and worker runtime roles for application traffic. Never `cc_owner`, a superuser, or a `BYPASSRLS` login for the job |
| Grants | Migrations `20261024100000_key_reseal.sql`, `20261209100000_key_reseal_definer_role.sql` and
  `20261209110000_key_reseal_progress.sql`: `cc_worker` executes `reseal_pending_users(smallint,
  uuid, integer)`, `reseal_pending_taxpayers(smallint, uuid, integer)`,
  `reseal_pending_devices(smallint, uuid, integer)`, `key_usage()`, and the cursor functions
  `key_reseal_cursor(text)` / `key_reseal_save_cursor(text, text)` (allowlisted targets,
  UUID-or-empty cursor). They return ids or counts only and are owned by the NOLOGIN
  `cc_reseal_definer`, whose policies are gated on the role itself (no session setting): read-only
  on users, taxpayers and devices, read-write only on its own `key_reseal_progress` table (RLS
  enabled and forced); row rewrites use per-user RLS and column grants. A re-seal leaves
  `updated_at` unchanged |
| Gate | WP3 security and tech-lead gates for this version of the worker and migration must pass before a shared-environment rotation |
| Deploy order | Two phases: (A) every API and worker instance learns the new key as *previous* while the old key stays active; (B) only then swap them. `key_reseal` starts on its own once a worker runs phase B. Remove the old key only after readiness is zero and the rollback retention period has passed |

## 0. Prerequisites

1. Confirm the migrations `20261024100000_key_reseal.sql` and
   `20261209100000_key_reseal_definer_role.sql` are applied. Both refuse to run, with a hint,
   until their bootstrap role exists (`cc_owner` has NOCREATEROLE): `cc_worker_definer`
   ([withholdings-backfill runbook §0](withholdings-backfill.md#0-once-per-environment-the-cc_worker_definer-role))
   and `cc_reseal_definer`. Locally `make -C backend db-reset` recreates both from
   `infra/local/postgres/bootstrap/roles.sql`. Elsewhere, once, as the bootstrap superuser:

   ```sql
   CREATE ROLE cc_reseal_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
   GRANT cc_reseal_definer TO cc_owner WITH INHERIT FALSE, SET TRUE;
   ```

   `20261209100000` re-creates the functions in one transaction, so a `key_reseal` call sees the
   old or the new ones; applying it between two runs avoids even a lock wait. The worker connects as `cc_worker`; do not run
   the readiness query as an owner or superuser.
2. Confirm the key rotation and the maintenance window with the owner. Identify the exact
   ciphertext target or targets to rotate and record the currently deployed key ids. Decide the
   retention period for the old key before starting.
3. Confirm that API and worker deployments can receive the same active and previous settings.
   For `RFC_ENC_KEY` and `AUTH_EMAIL_KEY`, the worker's optional re-seal configuration is loaded
   through `LoadResealKeys`; push token keys are already loaded for reminders. Outbox keys are
   used for email delivery and drain naturally rather than being re-sealed.

## 1. Generate and store the new key

1. Generate 32 random bytes and encode as hex, for example:

   ```sh
   openssl rand -hex 32
   ```

2. Put the value directly into the secret manager as `<new-key-hex>`. Never put key material in
   the repository, chat, a ticket, shell history, or logs.
3. Choose a key id not used by the current key, for example the next unused positive id within
   the configured range. Record the id, not the key value, in the change record.

## 2. Deploy both keys everywhere, in two phases

`key_reseal` is not started by hand: every worker runs it every 15 minutes and re-seals any row
whose key id differs from the worker's active id. A rolling deploy also runs old and new
instances side by side for a while. If one deploy both adds the new key and makes it active,
new API instances seal fresh writes with the new key, and a new worker starts re-sealing, while
API instances still on the old configuration cannot open those rows (reads fail until the
rollout ends). Avoid that window with two deploys:

1. **Phase A, make the new key readable everywhere.** Keep the current key and id as active and
   add the new key and id as *previous* (`X_PREVIOUS_KEY`, `X_PREVIOUS_KEY_ID`; the slot only
   means "also opens", and its id may be higher than the active one). Nothing is sealed with the
   new key yet and the job has nothing to do. Deploy to **all API and worker instances** and
   wait until every instance runs this configuration and is healthy.
2. **Phase B, make the new key active.** Swap the two: the new key and id become active, the old
   key and id become previous. Deploy to all API and worker instances. Every instance, old or
   new, can now open both versions, so the rollout is safe. While old and new workers overlap
   they may move a few rows back and forth between the two keys; both stay readable and the
   overlap ends with the rollout. Prefer stopping the old worker before starting the new one.

The settings are:

| Sealed value | Active settings | Previous settings |
|---|---|---|
| RFC | `RFC_ENC_KEY`, `RFC_ENC_KEY_ID` | `RFC_ENC_PREVIOUS_KEY`, `RFC_ENC_PREVIOUS_KEY_ID` |
| Account email | `AUTH_EMAIL_KEY`, `AUTH_EMAIL_KEY_ID` | `AUTH_EMAIL_PREVIOUS_KEY`, `AUTH_EMAIL_PREVIOUS_KEY_ID` |
| Push token | `PUSH_TOKEN_ENC_KEY`, `PUSH_TOKEN_ENC_KEY_ID` | `PUSH_TOKEN_ENC_PREVIOUS_KEY`, `PUSH_TOKEN_ENC_PREVIOUS_KEY_ID` |
| Auth email outbox | `AUTH_OUTBOX_KEY`, `AUTH_OUTBOX_KEY_ID` | `AUTH_OUTBOX_PREVIOUS_KEY`, `AUTH_OUTBOX_PREVIOUS_KEY_ID` |

Keep all unchanged keys and ids as they are. The worker needs `RFC_ENC_KEY` and/or
`AUTH_EMAIL_KEY` with their corresponding `_ID` and `_PREVIOUS_KEY` settings to re-seal those
columns. It already loads `PUSH_TOKEN_ENC_KEY` and `PUSH_TOKEN_ENC_KEY_ID` for the reminders
job; provide the previous push key settings during rotation. The `auth_email_outbox.payload`
uses `AUTH_OUTBOX_KEY`; retain its previous key until queued payloads drain (15-minute lifetime).
The `key_reseal` job does not rewrite outbox rows.

## 3. Run or wait for `key_reseal`

The worker schedules `key_reseal` every 15 minutes. A run has a 10-minute timeout, processes
pages of 200 rows, and handles at most 50 pages per column per run. Each target's last scanned
id is persisted in `key_reseal_progress` and used as the next run's starting hint. When a scan
reaches the end, the cursor resets to the beginning so unreadable rows are retried on a later
pass. If the cursor cannot be read or saved (for example a worker deployed before its migration),
the run logs `re-seal cursor unavailable` with the target and step, scans that column from the
start and goes on. The row's key id remains the correctness checkpoint; losing/resetting the cursor costs
time only. Concurrent workers may overwrite the progress hint (last writer wins), which can
repeat work or delay a pass but cannot skip rows permanently. Each run remains bounded to
50 × 200 = 10,000 ids per column. Re-sealed rows drop out of the pending set; unreadable rows
stay pending, but no longer starve later rows across repeated runs. On any non-zero `unreadable`,
the operator:

1. Watches `unreadable` in every `key reseal column` log line, not only `rows_on_old_keys`.
2. On any non-zero `unreadable`, stops and finds the cause before the next rotation step:
   usually a missing or wrong `X_PREVIOUS_KEY` / `X_PREVIOUS_KEY_ID` on the worker. Fix the
   configuration and redeploy the worker.
3. If rows stay unreadable with every key that was ever active, they are corrupt. Bring the
   count (never ids or values in a ticket or chat) to the owner; repairing or removing those rows
   (for example re-capturing the value from the user, or deleting a device row so the app
   registers again) is a data change that needs owner approval.
4. Waits for the next run (or restarts the worker) and confirms `unreadable` is zero and
   `rows_on_old_keys` keeps falling.

Do not start a separate ad hoc query that reads ciphertext.

For each column, the worker scans pending row ids using keyset pagination, then locks and
re-checks each row in the owner's unit of work before re-sealing it. It can process these
columns: `users.email_encrypted`, `taxpayers.rfc_encrypted` (including archived taxpayers), and
`devices.token_ciphertext`. The worker reports all targets even when it was not given optional
RFC or email keys.

## 4. Verify readiness and unreadable rows

Review logs for `key reseal column`, `key usage`, and `key reseal finished`. The column log's
`rows_on_old_keys` field is the readiness metric. It must be zero for each rotated column, and
`unreadable` must be zero. An unreadable row is left unchanged and remains in the old-key count;
stop key removal, investigate the missing key or authentication failure, and rerun after the
cause is resolved.

You can also query the exact readiness function as `cc_worker`:

```sql
SELECT target, version, row_count FROM key_usage();
```

For each rotated target, sum the `row_count` values for versions other than the active key id;
that total must be zero. The function returns counts only. It also reports hash-version counts
for `users.email_hash`, `taxpayers.rfc_hash`, and `devices.token_hmac`; these are peppered lookup
hashes and are not re-sealed by this job. Pepper rotation is out of scope.

If `PUSH_TOKEN_INDEX_PEPPER` is ever rotated, it also keys the subscriptions user hash
(MODULE-subscriptions §3.3): every hash changes, so recompute
`REVENUECAT_SANDBOX_ALLOWED_USERS` in the same change (otherwise the App Review sandbox
account silently loses `pro`) and expect log correlation by `user_hash` to break at the
rotation.

## 5. Remove the previous key

After all rotated targets report zero `rows_on_old_keys`, `unreadable` is zero, and the owner
approves readiness, remove the corresponding `X_PREVIOUS_KEY` and `X_PREVIOUS_KEY_ID` settings
from API and worker configuration and redeploy all instances. Keep the old key in the secret
manager for the agreed rollback retention period after removal (at least 30 days unless the owner sets a longer one in the change record). Do not
delete the secret before that period ends.

For the outbox key, first confirm queued payloads have drained before removing
`AUTH_OUTBOX_PREVIOUS_KEY` and `AUTH_OUTBOX_PREVIOUS_KEY_ID`.

## 6. Rollback

- **Before step 5:** restore the old key and id as active and the new key and id as previous on
  every API and worker instance, then redeploy. The job will re-seal rows back to the restored
  active key. Keep both versions available until the reverse re-seal reaches zero old-key rows.
- **After step 5:** rollback is impossible without the old key. Restore it from the secret
  manager, configure it as previous alongside the current active key, and redeploy all API and
  worker instances before any further action. This is why the old key remains in the secret
  manager through the retention period.

For outbox payloads, retain both key versions until the 15-minute queue lifetime has passed;
the outbox is not handled by `key_reseal`.
