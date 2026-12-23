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
--   KT_OWNER_VERIFIER, KT_APP_VERIFIER, KT_WEBHOOK_VERIFIER, KT_WORKER_VERIFIER
--   psql "host=127.0.0.1 port=5432 user=postgres dbname=kontla sslmode=disable" \
--     --no-psqlrc -v ON_ERROR_STOP=1 -v db_name=kontla -f bootstrap-roles.sql
--
-- (sslmode=disable only on the loopback leg to the Cloud SQL Auth Proxy, which itself
-- talks TLS to the instance.)
--
-- Differences from the local script, all forced by Cloud SQL:
--   * `postgres` has CREATEROLE but is not a superuser. Since PostgreSQL 16 the creator
--     of a role gets only ADMIN on it, so `postgres` grants itself SET on kt_owner, runs
--     the database and schema grants AS kt_owner (a non-owner's GRANT only warns), and
--     revokes the membership at the end. It keeps ADMIN on the roles it created (PostgreSQL
--     16+), so `postgres` stays a break-glass identity: runbook §3.2 step 7 and §8.
--   * template1 may belong to cloudsqladmin: its REVOKE then only WARNS ("no privileges
--     could be revoked"). If so, check-runtime-role.sql reports "can CONNECT to a
--     maintenance database" for template1 on Cloud SQL; that one finding is a platform
--     limit (template1 holds no data), every other check must pass (runbook §3).

\set ON_ERROR_STOP on

\getenv kt_owner_verifier KT_OWNER_VERIFIER
\getenv kt_app_verifier KT_APP_VERIFIER
\getenv kt_webhook_verifier KT_WEBHOOK_VERIFIER
\getenv kt_worker_verifier KT_WORKER_VERIFIER

-- Refuse anything that is not a SCRAM-SHA-256 verifier (a plaintext password would
-- otherwise be accepted, and hashed by the server, without complaint). An unset
-- variable stays a literal :'name' and fails the same check.
SELECT bool_and(v ~ '^SCRAM-SHA-256\$[0-9]+:[A-Za-z0-9+/=]+\$[A-Za-z0-9+/=]+:[A-Za-z0-9+/=]+$') AS verifiers_ok
FROM (VALUES (:'kt_owner_verifier'), (:'kt_app_verifier'), (:'kt_webhook_verifier'), (:'kt_worker_verifier')) AS t(v)
\gset
\if :verifiers_ok
\else
  DO $$ BEGIN RAISE EXCEPTION 'set KT_OWNER_VERIFIER, KT_APP_VERIFIER, KT_WEBHOOK_VERIFIER and KT_WORKER_VERIFIER to SCRAM-SHA-256 verifiers (backend/cmd/scram-verifier)'; END $$;
\endif

BEGIN;

CREATE ROLE kt_owner   LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS INHERIT;
CREATE ROLE kt_app     LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
CREATE ROLE kt_webhook LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
CREATE ROLE kt_worker  LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
-- Attach the SCRAM verifiers (never plaintext; see backend/cmd/scram-verifier).
SELECT format('ALTER ROLE %I WITH ' || 'PASSWORD %L', role_name, verifier)
FROM (VALUES ('kt_owner', :'kt_owner_verifier'), ('kt_app', :'kt_app_verifier'),
             ('kt_webhook', :'kt_webhook_verifier'), ('kt_worker', :'kt_worker_verifier')) AS v(role_name, verifier)
\gexec
CREATE ROLE kt_auth_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT kt_auth_definer TO kt_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE kt_worker_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT kt_worker_definer TO kt_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE kt_reseal_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT kt_reseal_definer TO kt_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE kt_legal_loader NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT kt_legal_loader TO kt_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE kt_comp_admin NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT kt_comp_admin TO kt_owner WITH INHERIT FALSE, SET TRUE;
CREATE ROLE kt_audit_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT kt_audit_definer TO kt_owner WITH INHERIT FALSE, SET TRUE;

ALTER ROLE kt_app     SET statement_timeout = '15s';
ALTER ROLE kt_app     SET idle_in_transaction_session_timeout = '30s';
ALTER ROLE kt_webhook SET statement_timeout = '15s';
ALTER ROLE kt_webhook SET idle_in_transaction_session_timeout = '30s';
ALTER ROLE kt_worker  SET statement_timeout = '60s';
ALTER ROLE kt_worker  SET idle_in_transaction_session_timeout = '60s';

-- Temporary: lets `postgres` act as kt_owner for the ownership steps (revoked below).
GRANT kt_owner TO postgres WITH INHERIT FALSE, SET TRUE;
REVOKE ALL ON DATABASE postgres FROM PUBLIC;
REVOKE ALL ON DATABASE template1 FROM PUBLIC;
ALTER DATABASE :"db_name" OWNER TO kt_owner;

-- As the new owner: a GRANT by a non-owner only warns, so these must run as kt_owner.
SET ROLE kt_owner;
REVOKE ALL ON DATABASE :"db_name" FROM PUBLIC;
GRANT CONNECT ON DATABASE :"db_name" TO kt_app, kt_webhook, kt_worker;
ALTER SCHEMA public OWNER TO kt_owner;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO kt_app, kt_webhook, kt_worker;
ALTER DEFAULT PRIVILEGES FOR ROLE kt_owner REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
RESET ROLE;

REVOKE kt_owner FROM postgres;

COMMIT;
