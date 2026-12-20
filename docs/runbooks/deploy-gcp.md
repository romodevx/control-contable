# Runbook: GCP bootstrap, deploys and rollback (REL-01, REL-02)

How the backend reaches Google Cloud: one-time bootstrap of `staging` and `prod`, the
first deploy, everyday deploys, rollback, and what it costs at launch. Hosting decision:
[ADR-0001](../adr/0001-stack.md) (Cloud Run + Cloud SQL PostgreSQL 18 in
`northamerica-south1`, Secret Manager), approved by the owner on 2026-12-18 (OB3).

| | |
|---|---|
| Owner | devops-sr (IaC, pipeline), owner (accounts, approvals, secret values, every apply and deploy) |
| Code | `infra/gcp/` (Terraform), `backend/Dockerfile`, `.github/workflows/deploy.yml`, `infra/gcp/db/bootstrap-roles.sql` |
| Approvals | Every `terraform apply`, every production deploy and the `DEPLOY_ENABLED` switch need the owner's yes |
| Related | [legal-corpus-update](legal-corpus-update.md), [key-rotation](key-rotation.md) (§0 roles, rotations), [withholdings-backfill](withholdings-backfill.md) §0, [reminders](reminders.md) (Firebase, OB9), [records-purge](records-purge.md) |

**Never** put a project id, account, email, password, key or DSN in the repository, a
ticket, chat or shell history. Commands below use `<placeholders>`; the real values live in
`terraform.tfvars` / `backend.hcl` (git-ignored), Secret Manager, and GitHub environment
variables.

## 0. Topology

| Piece | staging (`cc-staging-*`) | prod (`cc-prod-*`) |
|---|---|---|
| Project | `<staging-project-id>` | `<prod-project-id>` (separate project: separate IAM, billing view, blast radius) |
| API | Cloud Run service, 1 vCPU / 1 GiB, `GOMEMLIMIT=870MiB`, 0–2 instances | same size, 1–6 instances (1 warm: no cold start in the p95 budget) |
| Worker | Cloud Run **worker pool** (the binary serves no HTTP), 1 instance, 1 vCPU / 512 MiB | same |
| Migrations | Cloud Run job `migrate up`, as `cc_owner`, run by CD before every deploy | same |
| Database | Cloud SQL PG 18 Enterprise `db-f1-micro`, ZONAL, private IP, 7 backups, 7-day PITR | `db-custom-1-3840`, ZONAL (REGIONAL = owner decision), 30 backups, 7-day PITR |
| Images | Artifact Registry `control-contable` (immutable tags = git SHA, cleanup policy) | pulls the **same** images from the staging registry; prod never builds |
| CI identity | WIF provider: this repo + GitHub environment `staging` + `refs/heads/dev` | this repo + environment `production` + `refs/heads/main` |

Each workload has its own service account and reads only its own secrets: the API
(`cc_app`) and worker (`cc_worker`) each have a `DATABASE_URL`; API and worker also receive
the optional `SUBSCRIPTIONS_DATABASE_URL` as `cc_webhook`; migrate has
`MIGRATE_DATABASE_URL` (`cc_owner`). Backups, PITR logs and secret replicas stay in
`northamerica-south1`. Module flags stay in the database (seeded OFF by the migrations);
nothing here turns one on.

## 1. One-time: projects and APIs

Prerequisites on the operator's machine: `gcloud`, `terraform >= 1.9`, Docker, `openssl`,
`gh`, and `go` at the version in `backend/go.mod` (§3.2 runs `backend/cmd/scram-verifier`).
The Cloud SQL Auth Proxy (§3) is a Google binary the owner installs.

Run every command from the **repository root** unless the block says otherwise: §2 and §3
`terraform` commands run inside `infra/gcp/envs/<env>`, and the shell snippets that use
`backend/…` or `$PWD/infra/…` paths expect the root.

```sh
gcloud auth login
gcloud auth application-default login

for P in <staging-project-id> <prod-project-id>; do
  gcloud projects create "$P"
  gcloud billing projects link "$P" --billing-account=<billing-account-id>
  # Only what Terraform needs to start; Terraform enables the rest (modules/project).
  gcloud services enable serviceusage.googleapis.com cloudresourcemanager.googleapis.com \
    storage.googleapis.com --project "$P"
done
gcloud auth application-default set-quota-project <staging-project-id>
```

Budget alerts (cost guard), one per project, e.g. 50/90/100% of a monthly amount:

```sh
gcloud billing budgets create --billing-account=<billing-account-id> \
  --display-name="cc-staging" --budget-amount=<amount>USD \
  --filter-projects=projects/<staging-project-id> \
  --threshold-rule=percent=0.5 --threshold-rule=percent=0.9 --threshold-rule=percent=1.0
```

## 2. One-time: Terraform state bucket

One versioned bucket in the staging project holds both states (prefixes
`control-contable/staging` and `control-contable/prod`). GCS locks the state natively.

```sh
gcloud storage buckets create gs://<state-bucket-name> --project <staging-project-id> \
  --location=northamerica-south1 --uniform-bucket-level-access --public-access-prevention
gcloud storage buckets update gs://<state-bucket-name> --versioning
```

Then, in each of `infra/gcp/envs/staging` and `infra/gcp/envs/prod`:

```sh
cp backend.hcl.example backend.hcl            # bucket = "<state-bucket-name>"
cp terraform.tfvars.example terraform.tfvars  # fill in; both files are git-ignored
terraform init -backend-config=backend.hcl
```

`terraform.tfvars` must carry `github_repository_id` and `github_repository_owner_id`
before the first plan of §3.1: the WIF provider in the foundation pins the repository by
these immutable ids (§5, REL-09 F5). Get them with
`gh api repos/<github-owner>/<repo-name> -q '.id, .owner.id'`.

## 3. Apply order (per environment: staging first, then prod)

Every `apply` below is shown to the owner as a plan first (`terraform plan -out=tfplan`,
then `terraform apply tfplan`).

**3.1 Foundation** (`create_workloads = false`, the default): APIs, VPC, private services
access, Cloud SQL, the database, service accounts, empty secrets, WIF, deployer, registry
(staging). Prod also binds its Cloud Run service agent as reader of the staging registry,
so apply staging first.

```sh
terraform plan -out=tfplan && terraform apply tfplan
terraform output   # github_variables, secret_ids, db_private_ip, db_connection_name
```

**3.2 Database roles, once, before any migration** (the roles of
[key-rotation §0](key-rotation.md#0-prerequisites) and
[withholdings-backfill §0](withholdings-backfill.md), created by
`infra/gcp/db/bootstrap-roles.sql`, the Cloud SQL twin of the local `roles.sql`):

1. Set the Cloud SQL `postgres` password (prompted, not echoed):
   `gcloud sql users set-password postgres --instance=cc-<env>-pg --prompt-for-password --project <project-id>`
2. Temporarily give the instance a public IP for the Auth Proxy (still no authorized
   networks: only IAM-checked proxy connections): set `db_bootstrap_public_ip = true`, plan,
   apply.
3. In a second terminal: `cloud-sql-proxy --port 5432 <db_connection_name>`.
4. Generate the role passwords into shell variables (never typed, never echoed). Turn each
   into a SCRAM-SHA-256 **verifier** on this machine (`backend/cmd/scram-verifier`, stdlib
   only). Only the verifiers reach psql, read with `\getenv` (never in argv). The server
   never sees a password, so a logged failing statement leaks nothing usable (REL-09 F2).
   Then store each runtime DSN straight into its secret:

   ```sh
   set +o history 2>/dev/null || true           # bash; in zsh start the shell with HISTFILE=/dev/null
   for r in OWNER APP WEBHOOK WORKER; do
     pw=$(openssl rand -hex 24)
     export "CC_${r}_PASSWORD=$pw"
     export "CC_${r}_VERIFIER=$(printf '%s' "$pw" | (cd backend && go run ./cmd/scram-verifier))"
   done
   unset pw
   read -rs PGPASSWORD && export PGPASSWORD      # the postgres password from step 1
   # macOS/Windows (Docker Desktop) reach the proxy at host.docker.internal. On Linux that
   # name does not exist and the proxy listens on 127.0.0.1 only: add `--network host`
   # to `docker run` and use `host=127.0.0.1` in the connection string instead.
   docker run --rm -i -e PGPASSWORD -e CC_OWNER_VERIFIER -e CC_APP_VERIFIER \
     -e CC_WEBHOOK_VERIFIER -e CC_WORKER_VERIFIER \
     -v "$PWD/infra/gcp/db:/sql:ro" postgres:18.6 \
     psql "host=host.docker.internal port=5432 user=postgres dbname=control_contable sslmode=disable" \
       --no-psqlrc -v ON_ERROR_STOP=1 -v db_name=control_contable -f /sql/bootstrap-roles.sql

   # verify-ca against the instance's server CA, which Terraform mounts in every workload
   # at $(terraform output -raw db_ca_path). The binaries refuse anything weaker outside dev (F3).
   IP=<db_private_ip>; P=<project-id>; E=cc-<env>; CA=/secrets/db-ca/server-ca.pem
   dsn() { printf 'postgres://%s:%s@%s:5432/control_contable?sslmode=verify-ca&sslrootcert=%s' "$1" "$2" "$IP" "$CA"; }
   dsn cc_app    "$CC_APP_PASSWORD"    | gcloud secrets versions add "$E-api-database-url"     --data-file=- --project "$P"
   dsn cc_worker "$CC_WORKER_PASSWORD" | gcloud secrets versions add "$E-worker-database-url"  --data-file=- --project "$P"
   dsn cc_owner  "$CC_OWNER_PASSWORD"  | gcloud secrets versions add "$E-migrate-database-url" --data-file=- --project "$P"
   unset CC_OWNER_PASSWORD CC_APP_PASSWORD CC_WEBHOOK_PASSWORD CC_WORKER_PASSWORD \
     CC_OWNER_VERIFIER CC_APP_VERIFIER CC_WEBHOOK_VERIFIER CC_WORKER_VERIFIER PGPASSWORD
   ```

   The script refuses to run unless all four variables hold SCRAM verifiers. `cc_webhook`
   is the separate subscriptions pool role. Configure its optional DSN when the subscriptions
   module's deployment wiring is enabled; never give it to other workloads.
5. Check each runtime role from the same proxy (log in as `cc_app`, then `cc_worker`, with
   the password read from its secret, and run `infra/local/postgres/bootstrap/check-runtime-role.sql`).
   On Cloud SQL `template1` may belong to `cloudsqladmin`. Its `REVOKE` then only warns, and
   the check may report "can CONNECT to a maintenance database" for `template1`: accept that
   one finding only. The API and worker also run the role guard at start-up and refuse a
   privileged role.
6. Stop the proxy, set `db_bootstrap_public_ip = false`, plan, apply. From now on the
   database has a private IP only.
7. Retire the `postgres` password (REL-09 F8). `postgres` keeps ADMIN on the roles it
   created (PostgreSQL 16+), so it could re-grant itself `cc_owner` or reset its password.
   That makes it a **break-glass identity**, not a working account. Reset its password to a
   value nobody records: run
   `gcloud sql users set-password postgres --instance=cc-<env>-pg --prompt-for-password --project <project-id>`
   and paste the output of `openssl rand -base64 48` into the prompt without saving it.
   Keep `cloudsql.users.update` (Cloud SQL Admin) with the owner only. Terraform's alert
   "Cloud SQL user created, changed or deleted" fires on every use of it (§8).

**Every shared database (staging, then production) needs `cc_legal_loader` before the LG
migrations, and `cc_comp_admin` plus `cc_audit_definer` before the subscription migrations.**
Migrations `20261219180100_legal_corpus.sql` and `20261220000100_subscriptions_data.sql` raise
if their required roles are missing, so the
migrate job of the release that carries the LG epic fails on a database without it. A database
bootstrapped with the current `infra/gcp/db/bootstrap-roles.sql` (step 4 above; the local twin is
`infra/local/postgres/bootstrap/roles.sql`) already has it. Staging and production were
bootstrapped before the role was added, so each needs this step once, before that release's
`migrate up`. It is a schema change on a shared database: owner approval first. Connect as the
administrative bootstrap role (`postgres` on Cloud SQL, through the proxy of steps 1–3 and 6–7)
and run this idempotent step:

```sql
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'cc_legal_loader') THEN
    CREATE ROLE cc_legal_loader NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'cc_comp_admin') THEN
    CREATE ROLE cc_comp_admin NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'cc_audit_definer') THEN
    CREATE ROLE cc_audit_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
  END IF;
END
$$;
GRANT cc_legal_loader TO cc_owner WITH INHERIT FALSE, SET TRUE;
GRANT cc_comp_admin TO cc_owner WITH INHERIT FALSE, SET TRUE;
GRANT cc_audit_definer TO cc_owner WITH INHERIT FALSE, SET TRUE;
```

Run it before `migrate up`. The migration checks the role's least-privilege attributes and
membership and will stop if an existing role does not have the expected posture.
After the subscription migration, grant `cc_comp_admin` with `SET` only to each named Cloud SQL
IAM operator login that needs the comp CLI; also grant that login `CONNECT` on the application
database. Do not grant either privilege to an application service account.
Locally, the `cc_comp_operator` login uses SET-only membership to enter `cc_comp_admin`.
For each IAM database username, connect as the bootstrap administrator and run (substitute the
exact Cloud SQL IAM database role name):

```sql
GRANT CONNECT ON DATABASE control_contable TO "operator@example.com";
GRANT cc_comp_admin TO "operator@example.com" WITH INHERIT FALSE, SET TRUE;
```

**3.3 Workloads, after the application keys (§4)**: once every id in
`terraform output secret_ids` has a version, set `create_workloads = true`, plan, apply.
`secret_ids` lists `anthropic-api-key` only while `ai_enabled = true` (it is derived from the
secrets the workloads reference): with AI off the workloads start without it; when enabling AI
(§10) add a version before the apply that turns it on. This
creates the API service, worker pool and migrate job with Google's placeholder `hello` image;
CD replaces it on the first deploy and Terraform ignores the image afterwards.

## 4. Secret values

One secret per secret env var the binaries read
(`backend/internal/platform/config`). Every value is 32 random bytes as hex, distinct from
every other key (the binaries refuse duplicates) and **different per environment** (never
copy staging keys to prod). Write them without a trailing newline, straight from `openssl`:

```sh
P=<project-id>; E=cc-<env>
for s in auth-email-pepper auth-email-key auth-code-key auth-access-token-key auth-outbox-key \
         rfc-enc-key rfc-index-pepper push-token-enc-key push-token-index-pepper; do
  openssl rand -hex 32 | tr -d '\n' | gcloud secrets versions add "$E-$s" --data-file=- --project "$P"
done
```

| Secret (`cc-<env>-…`) | Env var | Read by |
|---|---|---|
| `api-database-url` / `worker-database-url` / `migrate-database-url` | `DATABASE_URL` / `DATABASE_URL` / `MIGRATE_DATABASE_URL` | api / worker / migrate (§3.2) |
| `auth-email-pepper`, `auth-code-key`, `auth-access-token-key`, `rfc-index-pepper` | same name, upper case | api |
| `auth-email-key`, `auth-outbox-key`, `rfc-enc-key`, `push-token-enc-key`, `push-token-index-pepper` | same name, upper case | api and worker |
| `anthropic-api-key` (optional, not random: an Anthropic Console key) | `ANTHROPIC_API_KEY`, injected only when `ai_enabled = true` | api (§10) |

**Offline escrow (REL-09 F4), before the first deploy writes data.** If an encryption key
is lost, every row it sealed is lost with it, and backups do not help. The secrets are
protected against destroy (`deletion_protection` plus `prevent_destroy`), but a human with
Secret Manager Admin can still delete them. Escrow the sealing keys and peppers offline once,
and again after every rotation:

```sh
P=<project-id>; E=cc-<env>
for s in auth-email-pepper auth-email-key auth-code-key auth-access-token-key auth-outbox-key \
         rfc-enc-key rfc-index-pepper push-token-enc-key push-token-index-pepper; do
  printf '%s=%s\n' "$s" "$(gcloud secrets versions access latest --secret "$E-$s" --project "$P")"
done | age -p > "cc-<env>-keys-$(date +%F).age"   # or gpg --symmetric; passphrase held by the owner
```

Copy the encrypted file to two offline media held by the owner (for example, a USB drive in a
safe plus a second location). Delete the local copy. Never put it in the repository, a
cloud drive, or chat. Record the date and the key ids (not the values) in the change log.
Restore: decrypt it and use `gcloud secrets versions add` for each line. `age` or `gpg` is a
local install the owner approves.

Key ids (`*_KEY_ID`) are plain env vars set by Terraform (`key_ids`, default 1). Retired
keys (`*_PREVIOUS_KEY`) exist only during a rotation: follow
[key-rotation](key-rotation.md), adding the secret and its env var in `modules/app/secrets.tf`.
The binaries read secrets as env vars resolved by Cloud Run at instance start, so a new
version takes effect on the next deploy (or `gcloud run services update <svc> --region …`).

Terraform values one secret itself: `cc-<env>-db-server-ca`. It holds the public server CA
of the instance, mounted at `/secrets/db-ca/server-ca.pem` in all three workloads for
`sslmode=verify-ca`. After a Cloud SQL server CA rotation, run `terraform apply` and then
redeploy, before the old CA expires.

Not declared, because no code reads them yet: an email provider key (OB2: the worker still
uses the log sender, so **staging and prod cannot deliver sign-up codes** until a provider
is chosen and wired) and `FCM_CREDENTIALS_JSON` (push uses the worker's own identity instead: set `fcm_project_id`
and Terraform grants it `roles/firebasecloudmessaging.admin` on that project; see
[reminders §2](reminders.md)).

## 5. GitHub: environments, variables, switch

```sh
R=<github-owner>/<repo-name>
# staging: deployable from dev only
gh api -X PUT "repos/$R/environments/staging" --input - <<'JSON'
{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
gh api -X POST "repos/$R/environments/staging/deployment-branch-policies" -f name=dev -f type=branch
# production: required reviewer (the owner) and main only
gh api -X PUT "repos/$R/environments/production" --input - <<JSON
{"reviewers": [{"type": "User", "id": $(gh api user -q .id)}],
 "prevent_self_review": false,
 "deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
gh api -X POST "repos/$R/environments/production/deployment-branch-policies" -f name=main -f type=branch
```

The WIF provider accepts only `deploy.yml` on `dev` (staging) or `main` (production), and
only for this repository by immutable id (REL-09 F5). Put the ids in each `terraform.tfvars`
before §3.1 (see §2): `gh api repos/$R -q '.id, .owner.id'`.

Environment variables, from `terraform output github_variables` of each env (none is a
secret; WIF needs no key). For production, `GCP_REGISTRY` is the **staging** registry path:

```sh
for kv in GCP_PROJECT_ID=… GCP_REGION=… GCP_WIF_PROVIDER=… GCP_DEPLOYER_SA=… GCP_REGISTRY=… \
          API_SERVICE=… WORKER_POOL=… MIGRATE_JOB=…; do
  gh variable set "${kv%%=*}" --env staging --body "${kv#*=}" --repo "$R"
done
# repeat with --env production
```

Last, with the owner's yes: `gh variable set DEPLOY_ENABLED --body true --repo "$R"`.
Setting it to anything else stops every deploy at once.

## 6. First deploy

1. Staging: Actions → `deploy` → Run workflow from `dev`, environment `staging`, empty
   `image_tag` (builds the dev head). Afterwards every merge to `dev` that changes runtime
   backend code deploys once the `backend` workflow passes. A run whose commit is no longer
   the `dev` tip is skipped (a notice says so). `backend` runs on every push to `dev`, so
   even a docs-only tip gets its own run, and that run diffs from the last SHA deployed to
   staging: the tip's run deploys the skipped change. If the tip is red, fix it or
   dispatch staging from `dev`.
2. Watch the run: build → build-provenance attestations → digests resolved and attestations
   verified (`gh attestation verify`, signer `deploy.yml`, source `refs/heads/dev`, source
   commit = the deployed SHA) →
   vulnerability scan gate (§6.1) → migrate job (`gcloud run jobs executions list --job cc-staging-migrate`)
   → API revision with no traffic → `/healthz` smoke on its tag URL (`status: ok` requires
   the database) → 100% traffic → worker pool.
3. Check: `curl -s <api_url>/healthz` → `{"database":"ok","status":"ok","version":"<sha>"}`;
   worker logs show `worker started` and `leadership acquired`
   (`gcloud logging read 'resource.type="cloud_run_worker_pool"' --limit 20 --project …`).
4. Production, after staging has run that SHA and the release is on `main`. The
   `production` environment deploys only from `main`, so the **first** production deploy
   waits for the first release merge `dev` → `main` (owner approval, merge commit + SemVer
   tag; `rules/git-workflow`). Then: Run workflow
   from `main`, environment `production`, `image_tag=<full dev SHA from the staging run
   summary>`. The job waits for the owner's approval in the `production` environment. It
   deploys the verified digests, then tags them `prod-<sha>`. The registry keeps `prod-*`
   tags forever, so every production release stays available as a rollback target.
   An image without a valid attestation for that commit (pushed by hand, a tag created
   outside the workflow, or a build whose attestation step failed in a run that is not
   re-run) is refused: see §6.2.
5. Once per environment, after the first migrate job that creates `deployment_marker`
   (migration `20261220001100`): connect as `cc_owner` (the `migrate-database-url` secret)
   and write the environment row, or `cmd/comp` refuses that database:

   ```sql
   INSERT INTO deployment_marker (environment) VALUES ('staging')  -- 'dev' / 'production'
   ON CONFLICT (singleton) DO UPDATE SET environment = excluded.environment, set_at = now();
   ```

   Check: an operator's `cmd/comp list` runs instead of refusing with "no deployment_marker
   row" (runbooks/subscriptions.md, Environment marker).
6. After the first production deploy: `/projects register control-contable <port> <path>`.

### 6.1 Container vulnerability scan (evidence, REL-09 I5)

Terraform enables `containerscanning.googleapis.com` on the registry (staging) project
(`enable_container_scanning`, default `true`). Artifact Analysis scans every pushed image
(OS packages of the distroless base and the Go modules and standard library in the
binaries). Every deploy, staging and production, waits for the scan of each digest it is
about to run and **fails on any CRITICAL finding**, or when no finished scan exists
(fail closed). The CRITICAL count is cross-checked against the scan's vulnerability
summary; a mismatch or an output it cannot parse also fails closed
(`scripts/deploy/scan-summary.sh`, tested in the `infra` workflow). So does a scan older
than 7 days (`MAX_SCAN_AGE_DAYS`): continuous analysis stops for images idle 30 days, so a
late promotion of an old SHA needs a fresh scan (pull the digest once, or rebuild from
`dev`). Production re-checks the promoted digests, so a CVE published after the
staging run still blocks the promotion.

The repository is public, so nothing published by the workflow names a vulnerability
(PR-1 security S2). Evidence, kept for each deploy run:

- **Run summary** → "Vulnerability scan (Artifact Analysis)": per image, digest, scan
  status and CRITICAL/HIGH/MEDIUM counts.
- **Run artifact** `vulnerability-scan-<environment>-<sha>-<attempt>` (90 days): per image
  only the digest, scan status, scan time, record time and per-severity counts.
- **Full report (CVE ids, packages, fixed versions): only in Artifact Analysis**, private
  to the staging project, readable by the owner (or anyone with
  `roles/containeranalysis.occurrences.viewer` there), for as long as the image exists:
  `gcloud artifacts docker images describe <registry>/<image>@<digest> --show-package-vulnerability --project <staging-project-id>`,
  or the console: Artifact Registry → `control-contable` → image → digest → Vulnerabilities.
  Never paste it into an issue, PR or release note.

The first production deploy needs one passing staging run of the release SHA; link its run
(summary + artifact) in the release notes as the scan evidence. A CRITICAL finding is
fixed, never waived in the workflow: bump the base image digest or the Go toolchain in
`backend/Dockerfile` (or the vulnerable module in `go.mod`), merge, and promote the new SHA.

### 6.2 Refused image provenance (build job, PR-1 security S1)

The build job refuses `<image>:<sha>` when its digest does not verify (signer `deploy.yml`,
ref `dev`, commit `<sha>`) and it is not a digest that an earlier attempt of the **same
run** pushed and recorded (artifact `build-digests-<run_id>-<attempt>`). The one case it
repairs by itself is a failed attestation step: **re-run that run** (Actions → the run →
Re-run failed jobs) and it attests the recorded digest. Never dispatch a new run for that.

Any other refusal (an attestation from another signer, ref or commit; a tag created outside
the workflow; an attestations API error that persists) needs the owner:

1. Inspect it: `gh attestation verify oci://<registry>/<image>@<digest> --repo <owner>/<repo>`
   and `gcloud artifacts docker images describe <registry>/<image>:<sha> --project <staging-project-id>`.
   Treat an unexpected digest as a security incident (who created the tag: Cloud Audit
   Logs, `artifactregistry.googleapis.com` data access in the staging project).
2. With the owner's yes (a deletion), remove the tag(s) of that SHA:
   `gcloud artifacts docker tags delete <registry>/<image>:<sha> --project <staging-project-id>`.
3. Dispatch staging from `dev` again: it rebuilds, pushes and attests.

Residual: the production promoter role holds `artifactregistry.tags.create` on the whole
repository (it writes `prod-<sha>`), so it could create `<image>:<sha>` for a SHA not built
yet. That now fails the build (no matching attestation) instead of being attested.

## 7. Rollback

The run summary of every deploy prints the exact rollback command and the revision that
was serving before it.

- **API** (seconds, no rebuild): `gcloud run services update-traffic cc-<env>-api --region northamerica-south1 --project <project-id> --to-revisions <previous-revision>=100`.
  List revisions with `gcloud run revisions list --service cc-<env>-api --region northamerica-south1`.
  A revision that fails its start-up probe or the `/healthz` smoke never gets traffic.
- **Older production release**: every promoted image keeps its `prod-<sha>` tag. Dispatch
  `deploy` from `main` with `image_tag=<that sha>`. It re-verifies the attestation and
  migrations are a no-op.
- **Migration `20261219180600_ai_activity_suggestions` Down** deletes every `ai_usage` and
  `ai_idempotency_keys` row of kind `activity` before narrowing the kind constraints. That
  loses the activity-suggestion metering history and frees that day's billed-call caps by
  the deleted calls. Prefer rolling the API back (above) and leaving the schema expanded.
- **Worker**: `gcloud run worker-pools update-instance-split cc-<env>-worker --region northamerica-south1 --to-revisions <previous-revision>=100`,
  or redeploy the previous image: `gcloud run worker-pools deploy cc-<env>-worker --image <registry>/worker:<previous-sha> --region northamerica-south1`.
- **Schema**: migrations are expand/contract, so the previous revision runs on the new
  schema; do not run `migrate down` in a shared environment without the owner and db-sr.
  In production the binary refuses `down` unless the execution sets
  `MIGRATE_ALLOW_DOWN=break-glass` (REL-09 F7):
  `gcloud run jobs execute cc-prod-migrate --region northamerica-south1 --args down --update-env-vars MIGRATE_ALLOW_DOWN=break-glass --wait`,
  only after a fresh on-demand backup (`gcloud sql backups create --instance cc-prod-pg`).
  Data loss or corruption: restore with PITR to a new instance
  (`gcloud sql instances clone cc-<env>-pg <new-name> --point-in-time <RFC3339>`), verify,
  then repoint the DSN secrets (REL-03 restore-drill runbook).
- **Stop all deploys**: `gh variable set DEPLOY_ENABLED --body false`.

## 8. Break-glass: database superuser access (REL-09 F8)

Use it only for an incident that `cc_owner`, through a migration, cannot fix. The owner runs
it and records it in the incident log.

1. Announce it. The alert "Cloud SQL user created, changed or deleted" will fire; that is
   expected.
2. Set a temporary `postgres` password (prompted):
   `gcloud sql users set-password postgres --instance=cc-<env>-pg --prompt-for-password --project <project-id>`.
3. Connect through the Auth Proxy as in §3.2 (temporary public IP plus `cloud-sql-proxy`).
   `postgres` has no CONNECT on `control_contable`. Connect to the `postgres` database and
   `GRANT cc_owner TO postgres WITH INHERIT FALSE, SET TRUE`, then `\c control_contable`
   and `SET ROLE cc_owner` for the fix. Keep every statement in the incident log.
4. Undo: `REVOKE cc_owner FROM postgres`, turn off the public IP, and retire the `postgres`
   password again (§3.2 step 7).
5. Rotate any role password the session could have read or changed (new verifier with
   `ALTER ROLE ... PASSWORD '<verifier>'`, new DSN version, redeploy).

Destroy protection (REL-09 F4): the Cloud SQL instance and the application database
(`deletion_policy = ABANDON`), and every application secret, carry `prevent_destroy`, and
the provider also has `deletion_protection`. Removing an environment on purpose takes a
reviewed code change that lifts these first. An accidental rename fails at plan.

## 9. Monthly cost at launch (estimate)

List prices for `northamerica-south1` were not queried (no GCP account yet); the figures use
the public US list prices plus about 20% for the Mexico region, low launch traffic (well
inside the Cloud Run free tier for requests), and no committed-use discounts. Confirm with
the GCP pricing calculator before the first apply; the budgets of §1 alert on drift.

| Item | staging | prod (ZONAL) |
|---|---|---|
| Cloud SQL instance | `db-f1-micro`: ~$11 | `db-custom-1-3840`: ~$60 (REGIONAL: ~$120) |
| Cloud SQL storage + backups + PITR logs | ~$3 | ~$8 |
| Cloud Run API | ~$0–2 (scales to zero) | ~$20 (1 warm idle instance + traffic) |
| Cloud Run worker pool, 1 vCPU / 512 MiB always on | ~$55 | ~$55 |
| Secret Manager (13 secrets; the AI key has no version until §10), Artifact Registry, logging, network | ~$2 | ~$2 |
| **Total** | **~$70/month** (~$15 with `worker_instances = 0`) | **~$145/month** (~$205 with REGIONAL) |

The always-on worker is the largest line. Cheaper options, both owner decisions: pause the
staging worker between test windows (`worker_instances = 0`), or have backend-sr add a
run-once mode to `cmd/worker` so it runs as a Cloud Scheduler-triggered Cloud Run job
(a few dollars a month; the jobs already tolerate gaps: leader lock, idempotent runs).

## Load and activate a legal corpus version

Run `corpusingest` from a reviewed source configuration, then inspect the manifest, source
snapshots and passage JSONL in the corpus PR. `corpusload` verifies the official URL and source
SHA-256, then runs the same extractor and splitter on each `.source` snapshot. It rejects the
dataset unless every passage's key, reference, ordinal, text, normalized text and content
SHA-256 exactly match the derived output in the same order. The passage SHA-256 is over the
exact UTF-8 `text` bytes. Keep the generated files together; each document has a `.source`
snapshot for independent source-hash verification.

Regenerate the catalog rule-reference seed after any migration that changes
`category_regime_rules`, using a migrated database, then review the complete JSON diff:

```sh
cd backend
DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/rulerefs -output internal/legalcorpus/refs/rule_refs.json
```

`rule_refs.json` is a draft transcription of catalog `legal_basis` strings. Its `low`
confidence and source metadata are deliberate; the CPA must review each rule, preserve the
basis text, and sign off at LG-4.4. After loading a draft, check all references against that
version before approval:

```sh
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload verify-refs -version <year.version>
```

Before any database write, have the CPA review the dry-run key diff and sign off the changed
legal passages and the rule/article and activity-hint maps:

```sh
cd backend
# Dry-run first; it is read-only and prints the canonical content digest for the CPA to sign:
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload load -dir ../legalcorpus/<year>/<version> -dry-run
# Load only after the CPA reviews and approves the diff:
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload load -dir ../legalcorpus/<year>/<version> -confirm-production
```

`corpusload` and `activityload` need `APP_ENV` (`dev`, `staging` or `production`) and, outside
dev, an owner DSN with `sslmode=verify-ca` plus `sslrootcert`, or `verify-full` (the `cmd/migrate` guard). In staging
and production every write (`load`, `approve`, `activate`, `retire`) is refused unless it carries
`-confirm-production`, and it prints `target: <host>:<port>/<database> (APP_ENV=...)` before
writing: check that line names the database you meant. `load -dry-run`, `diff`, `verify` and
`verify-refs` are read-only and need no flag. `rulerefs` only reads the catalog and writes the
local seed file.

The command uses `DATABASE_URL_OWNER` for the `cc_owner` deploy connection and then runs one
transaction with `SET LOCAL ROLE cc_legal_loader`. To review the diff against the currently
active corpus first, use `-dry-run`; it reports added, removed and changed stable passage keys
and a canonical digest over the documents, passages and refs. Record that digest in the CPA
sign-off. A shared-environment load is an owner-approved deploy step.

After the CPA has approved the reviewed diff, the owner records the CPA reference and advances
the lifecycle using the owner-only connection:

```sh
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload approve -version <year.version> -cpa-reference <CPA-reference> -content-digest <CPA-signed-hex-digest> -confirm-production
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload activate -version <year.version> -confirm-production
```

Approval refuses while the committed seed contains `confidence: low`. After the CPA has
reviewed the rule map, the owner must explicitly pass `-allow-low-confidence`; the CLI logs
that override. This preserves the draft confidence metadata for LG-4.4 rather than silently
upgrading it.

Activation atomically retires the prior active release for that fiscal year. Use the explicit
retire command only when retiring a release without an immediate replacement:

```sh
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/corpusload retire -version <previous-active-version> -confirm-production
```

To roll back, retire the faulty active release, load the previous content under a new version,
repeat CPA review and approval, then activate that version. The database lifecycle is
forward-only; the version that was active before the faulty release is now `retired` and cannot
be reactivated. This preserves the audit trail while restoring the reviewed legal content.

The Down migration for `20261219180200_versioned_rule_legal_refs.sql` can restore its old
primary key only when no passage key is shared across corpus versions. If a ref exists in two
versions, rolling that migration back fails while recreating the old key; treat it as one-way
after versioned refs have been loaded. Its Up was intended for environments where the earlier
LG-1.5 table was still empty.

The legal-corpus p95 performance test (`TestSearch_p95AtTwentyVirtualUsers`, p95 ≤ 50 ms) is
environment-gated by `LEGALCORPUS_PERF_DOCUMENTS` and `LEGALCORPUS_PERF_PASSAGES`: CI skips it, so
**run it manually at every release that changes the corpus schema, the search query or the corpus
size**. Set both variables to the exact document and passage counts of the approved corpus version
(from its `manifest.json` and passage JSONL), with Docker running:

```sh
cd backend
LEGALCORPUS_PERF_DOCUMENTS=<documents> LEGALCORPUS_PERF_PASSAGES=<passages> \
  go test -tags=integration -count=1 -timeout 15m -run '^TestSearch_p95AtTwentyVirtualUsers$' -v \
  ./internal/legalcorpus/infra/postgres/
```

It seeds a synthetic corpus of that size, runs the 20-VU protocol (one-minute warm-up plus five
minutes) and logs p50/p95/p99 with the seed manifest hash. Attach that log line to the release PR.

## Load and activate the economic-activity catalog

LG-2.1 includes only loader tooling and the schema. It intentionally contains no real Anexo 6
rows. Before preparing real input, the owner must decide how the official SAT/DOF PDF will be
handled and reviewed. A CPA must review the catalog diff and every activity-to-expense-category
hint before approval. Use synthetic fixtures only in ordinary tests.

Create a dataset directory with exactly these inputs:

- `source.snapshot`: exact source bytes, saved without modification so its hash can be verified.
- `manifest.json`: `version` (`YYYY.N`), `source_description`, allow-listed HTTPS `official_url`,
  lowercase `source_sha256` of the exact source bytes, and `retrieved_at` (`YYYY-MM-DD`).
- `activities.jsonl`: one JSON object per line with `code`, `group`, `subgroup`, `description`,
  and `includes`. Keep rows sorted by code; do not include a header or blank lines.
- `hints.jsonl`: one JSON object per line with `group`, `category_code`, numeric `confidence`
  from 0 to 1, and boolean `reviewed`. Keep rows sorted by group and category code.

Example format only; these are synthetic values, not SAT content:

```json
{"version":"2099.0","source_description":"synthetic fixture","official_url":"https://www.sat.gob.mx/example.pdf","source_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","retrieved_at":"2099-01-01"}
```

```json
{"code":"101010","group":"Agricultura","subgroup":"Cultivo","description":"Cultivo sintético","includes":"Granos"}
```

```json
{"group":"Agricultura","category_code":"mercancia","confidence":0.8,"reviewed":false}
```

The reader rejects unknown JSON fields, invalid codes, duplicate rows, unlisted URL hosts,
unknown groups and malformed category codes. PostgreSQL enforces that each hint's category exists.
The loader runs in one transaction as `cc_legal_loader`; an identical version reload is a no-op,
and changed content for an existing version is rejected.

Review the diff against the active version, then load the dataset:

```sh
cd backend
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/activityload diff -dir ../activity-catalog/<year>/<version>
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/activityload load -dir ../activity-catalog/<year>/<version> -confirm-production
```

The diff prints the canonical digest and added, removed and changed activity codes. Give that
digest to the CPA. The owner-only lifecycle command checks the supplied digest against stored
catalog rows before recording approval. Activation retires the previous active version in the
same transaction; retired versions are retained and never reactivated.

```sh
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/activityload verify -version <year.version>
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/activityload approve -version <year.version> -cpa-reference <CPA-reference> -content-digest <CPA-signed-hex-digest> -confirm-production
APP_ENV=<env> DATABASE_URL_OWNER=<owner-dsn> go run ./cmd/activityload activate -version <year.version> -confirm-production
```

Use `retire -version <version>` only when retiring without a replacement. A shared-environment
load remains an owner-approved deploy step.

If a catalog was approved but never activated and should be replaced, retire it first, then load
the corrected dataset under a new version. Approved catalogs cannot return to draft, and catalog
versions are never reused; retirement preserves the approval record and history.

The AI wiring (§10) adds nothing while `ai_enabled = false`: a secret with no version and no
alert policy cost nothing. Enabled, it adds one secret version (~$0.06/month) and four
log-match alert policies (cents at most); the real cost is the Anthropic bill, bounded by the
app's global daily cap and the Anthropic Console spend limit.

## 10. Enable AI (`module_aiassist`) in an environment

Off by default: with `ai_enabled = false` the API gets neither `ANTHROPIC_API_KEY` nor any
`AI_*` variable (it runs on the backend defaults with AI unavailable), and no AI alert
exists. Wiring the key unconditionally would break every deploy: Cloud Run refuses a
revision whose secret has no version. Without a key the API logs `ai_provider_key_missing`
at INFO while AI is off, and at ERROR only when `module_aiassist` is ON or
`AI_PROVIDER_REQUIRED=true`, which Terraform sets on the API with `ai_enabled`. When `ai_enabled = true`,
the event is nearly unreachable because Cloud Run rejects a revision whose secret has no version.

Checklist (full commands in [aiassist: Enable AI](aiassist.md#enable-ai-in-an-environment)),
staging first, owner's yes on every environment change:

1. Anthropic Console: per-environment workspace and key, monthly **spend limit** set, Zero
   Data Retention requested if available.
2. Add the key version from stdin (`read -rs` + `printf | gcloud secrets versions add
   cc-<env>-anthropic-api-key --data-file=-`), never on the command line.
3. `ai_enabled = true` (+ `ai_settings` overrides) in `terraform.tfvars`; for production,
   include a low `ai_settings.global_daily_cost_cap_micro_usd` (for example `2000000`, $2/day)
   in this same apply, before the deploy. Plan shows only the API env/secret and four alert
   policies; apply (owner approval).
4. Re-run `deploy` for the serving SHA (Terraform's revision gets no traffic); startup logs
   show no `ai_provider_key_missing`.
5. `module_aiassist` ON in staging with a test account; production starts behind the low
   global cost cap applied in step 3 (flags are environment-wide).
6. Watch the alerts `ai_global_cost_cap_reached`, `ai_metering_failed`, `ai_circuit_opened`,
   `ai_provider_key_missing` (`infra/gcp/modules/app/monitoring.tf`).

Rollback: flag OFF (instant); then `ai_enabled = false`, apply, redeploy, disable the version.

## Subscription monitoring alerts

Subscription log metrics and alert policies exist only while `subscriptions_enabled = true`
(`infra/gcp/modules/app/monitoring_subscriptions.tf`). The list and what to do when one fires:
[subscriptions.md, Alerts](subscriptions.md#alerts).
