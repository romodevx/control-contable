-- One-time role bootstrap of a Cloud SQL environment (runbooks/deploy-gcp.md §3).
-- The Cloud SQL counterpart of infra/local/postgres/bootstrap/roles.sql: same roles,
-- attributes, memberships, timeouts and grants (roles: docs/architecture/data-model.md;
-- definer/loader roles: runbooks/key-rotation.md §0, withholdings-backfill.md §0,
-- deploy-gcp.md §3.2). Keep both
-- files in step.
--
-- Run ONCE per environment as the Cloud SQL `postgres` user (a cloudsqlsuperuser
-- member, not a real superuser), connected to the application database, BEFORE the
-- first migration. Passwords never reach this script, psql's argv or the server:
-- each role gets a SCRAM-SHA-256 VERIFIER computed on the client
-- (`backend/cmd/scram-verifier`) and read from the environment with \getenv
-- (REL-09 F2). A failed statement that PostgreSQL logs then shows only a verifier
-- of a 24-byte random secret. Procedure: runbooks/deploy-gcp.md §3.2.
--
--   CC_OWNER_VERIFIER, CC_APP_VERIFIER, CC_WEBHOOK_VERIFIER, CC_WORKER_VERIFIER
--   psql "host=127.0.0.1 port=5432 user=postgres dbname=control_contable sslmode=disable" \
--     --no-psqlrc -v ON_ERROR_STOP=1 -v db_name=control_contable \
--     -v deployment_env=<dev|staging|production> -f bootstrap-roles.sql
--
-- deployment_env marks the database (app.deployment_env): cmd/comp trusts it, never
-- the operator's APP_ENV, and refuses an unmarked shared database. Re-running only
-- this statement on an already bootstrapped instance is safe (runbooks/subscriptions.md).
--
-- (sslmode=disable only on the loopback leg to the Cloud SQL Auth Proxy, which itself
-- talks TLS to the instance.)
--
-- Differences from the local script, all forced by Cloud SQL:
--   * `postgres` has CREATEROLE but is not a superuser. Since PostgreSQL 16 the creator
--     of a role gets only ADMIN on it, so `postgres` grants itself SET on cc_owner, runs
--     the database and schema grants AS cc_owner (a non-owner's GRANT only warns), and
--     revokes the membership at the end. It keeps ADMIN on the roles it created (PostgreSQL
--     16+), so `postgres` stays a break-glass identity: runbook §3.2 step 7 and §8.
--   * template1 may belong to cloudsqladmin: its REVOKE then only WARNS ("no privileges
--     could be revoked"). If so, check-runtime-role.sql reports "can CONNECT to a
--     maintenance database" for template1 on Cloud SQL; that one finding is a platform
--     limit (template1 holds no data), every other check must pass (runbook §3).

\set ON_ERROR_STOP on

\getenv cc_owner_verifier CC_OWNER_VERIFIER
\getenv cc_app_verifier CC_APP_VERIFIER
\getenv cc_webhook_verifier CC_WEBHOOK_VERIFIER
\getenv cc_worker_verifier CC_WORKER_VERIFIER

-- Refuse anything that is not a SCRAM-SHA-256 verifier (a plaintext password would
-- otherwise be accepted, and hashed by the server, without complaint). An unset
-- variable stays a literal :'name' and fails the same check.
SELECT bool_and(v ~ '^SCRAM-SHA-256\$[0-9]+:[A-Za-z0-9+/=]+\$[A-Za-z0-9+/=]+:[A-Za-z0-9+/=]+$') AS verifiers_ok
FROM (VALUES (:'cc_owner_verifier'), (:'cc_app_verifier'), (:'cc_webhook_verifier'), (:'cc_worker_verifier')) AS t(v)
\gset
\if :verifiers_ok
\else
  DO $$ BEGIN RAISE EXCEPTION 'set CC_OWNER_VERIFIER, CC_APP_VERIFIER, CC_WEBHOOK_VERIFIER and CC_WORKER_VERIFIER to SCRAM-SHA-256 verifiers (backend/cmd/scram-verifier)'; END $$;
\endif

BEGIN;

CREATE ROLE cc_owner   LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS INHERIT;
CREATE ROLE cc_app     LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
CREATE ROLE cc_webhook LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
CREATE ROLE cc_worker  LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
-- Attach the SCRAM verifiers (never plaintext; see backend/cmd/scram-verifier).
SELECT format('ALTER ROLE %I WITH ' || 'PASSWORD %L', role_name, verifier)
FROM (VALUES ('cc_owner', :'cc_owner_verifier'), ('cc_app', :'cc_app_verifier'),
             ('cc_webhook', :'cc_webhook_verifier'), ('cc_worker', :'cc_worker_verifier')) AS v(role_name, verifier)
\gexec
CREATE ROLE cc_auth_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT cc_auth_definer TO cc_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE cc_worker_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT cc_worker_definer TO cc_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE cc_reseal_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT cc_reseal_definer TO cc_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE cc_legal_loader NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT cc_legal_loader TO cc_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE cc_comp_admin NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT cc_comp_admin TO cc_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE cc_audit_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT cc_audit_definer TO cc_owner WITH INHERIT FALSE, SET TRUE;

ALTER ROLE cc_app     SET statement_timeout = '15s';
ALTER ROLE cc_app     SET idle_in_transaction_session_timeout = '30s';
ALTER ROLE cc_webhook SET statement_timeout = '15s';
ALTER ROLE cc_webhook SET idle_in_transaction_session_timeout = '30s';
ALTER ROLE cc_worker  SET statement_timeout = '60s';
ALTER ROLE cc_worker  SET idle_in_transaction_session_timeout = '60s';

-- Temporary: lets `postgres` act as cc_owner for the ownership steps (revoked below).
GRANT cc_owner TO postgres WITH INHERIT FALSE, SET TRUE;
REVOKE ALL ON DATABASE postgres FROM PUBLIC;
REVOKE ALL ON DATABASE template1 FROM PUBLIC;
ALTER DATABASE :"db_name" OWNER TO cc_owner;
-- Before SET ROLE: a placeholder setting needs the bootstrap login, not the owner.
ALTER DATABASE :"db_name" SET app.deployment_env = :'deployment_env';

-- As the new owner: a GRANT by a non-owner only warns, so these must run as cc_owner.
SET ROLE cc_owner;
REVOKE ALL ON DATABASE :"db_name" FROM PUBLIC;
GRANT CONNECT ON DATABASE :"db_name" TO cc_app, cc_webhook, cc_worker;
ALTER SCHEMA public OWNER TO cc_owner;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO cc_app, cc_webhook, cc_worker;
ALTER DEFAULT PRIVILEGES FOR ROLE cc_owner REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
RESET ROLE;

REVOKE cc_owner FROM postgres;

COMMIT;
