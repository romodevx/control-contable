-- Role bootstrap for the LOCAL stack (P0-04). Roles: docs/architecture/data-model.md.
-- Run by initdb/10-roles.sh with psql variables :db_name and :kt_*_password.
--
-- Least privilege:
--   kt_owner    owns the database and schema public; runs goose migrations only.
--   kt_app      API. LOGIN, not owner, NOBYPASSRLS. CONNECT + USAGE only here.
--   kt_webhook  RevenueCat webhook pool. Same posture as kt_app.
--   kt_worker   Worker. Same posture as kt_app.
--   kt_auth_definer
--               NOLOGIN, NOBYPASSRLS. Owns the auth SECURITY DEFINER functions (M1-03)
--               and the API's device claim (M9-02 claim_push_token)
--               and reaches only the rows its narrow RLS policies allow. kt_owner is a
--               member WITH INHERIT FALSE, SET TRUE: it may SET ROLE to it (needed to hand
--               it the functions and to drop them on Down) but never inherits its
--               privileges or policies. No runtime role is a member.
--   kt_worker_definer
--               NOLOGIN, NOBYPASSRLS. Owns the worker's cross-user SECURITY DEFINER
--               functions (WH-08 withholding_backfill_users; M9 due_reminder_users), which
--               kt_worker may EXECUTE: the worker itself never sees a row outside a user's
--               context. Same membership posture as kt_auth_definer.
--   kt_legal_loader
--               NOLOGIN, NOBYPASSRLS. Loads the immutable public legal corpus while a
--               corpus version is draft; database triggers prevent later edits. kt_owner
--               may SET ROLE to it but never inherits its privileges. No runtime role is a
--               member.
--   kt_comp_admin
--               NOLOGIN, NOBYPASSRLS. Operator comp writes are restricted by the
--               entitlement RLS policy; kt_owner may SET ROLE, and local operator
--               logins receive SET-only membership.
--   kt_audit_definer
--               NOLOGIN, NOBYPASSRLS. Owns entitlement audit trigger and redaction /
--               purge functions; no runtime role is a member.
--   kt_reseal_definer
--               NOLOGIN, NOBYPASSRLS. Owns only the key re-seal SECURITY DEFINER functions
--               (ADR-0012: reseal_pending_*, key_usage), which kt_worker may EXECUTE. Its
--               read-only policies are gated on the role itself, so no session setting can
--               lend them to another function. Same membership posture as kt_auth_definer.
-- Table, sequence and function grants are NOT given here: they belong to the versioned
-- baseline migration (P0-10), which kt_owner runs, so every environment gets the same grants.
-- None of the roles is SUPERUSER, CREATEDB, CREATEROLE, REPLICATION or BYPASSRLS.

\set ON_ERROR_STOP on

CREATE ROLE kt_owner   LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS INHERIT
  PASSWORD :'kt_owner_password';
CREATE ROLE kt_app     LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT
  PASSWORD :'kt_app_password';
CREATE ROLE kt_webhook LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT
  PASSWORD :'kt_webhook_password';
CREATE ROLE kt_worker  LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT
  PASSWORD :'kt_worker_password';
-- Local-only operator identity. It shares the local owner password but has no owner
-- membership; all comp actions run after SET ROLE kt_comp_admin.
CREATE ROLE kt_comp_operator LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT
  PASSWORD :'kt_owner_password';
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
GRANT kt_comp_admin TO kt_comp_operator WITH INHERIT FALSE, SET TRUE;
CREATE ROLE kt_audit_definer NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
GRANT kt_audit_definer TO kt_owner WITH INHERIT FALSE, SET TRUE;

-- Runtime roles fail fast instead of piling up on locks or idle transactions.
ALTER ROLE kt_app     SET statement_timeout = '15s';
ALTER ROLE kt_app     SET idle_in_transaction_session_timeout = '30s';
ALTER ROLE kt_webhook SET statement_timeout = '15s';
ALTER ROLE kt_webhook SET idle_in_transaction_session_timeout = '30s';
ALTER ROLE kt_worker  SET statement_timeout = '60s';
ALTER ROLE kt_worker  SET idle_in_transaction_session_timeout = '60s';

ALTER DATABASE :"db_name" OWNER TO kt_owner;
REVOKE ALL ON DATABASE :"db_name" FROM PUBLIC;
GRANT CONNECT ON DATABASE :"db_name" TO kt_app, kt_webhook, kt_worker, kt_comp_operator;

-- The maintenance databases keep PostgreSQL's default ACL (PUBLIC: CONNECT, TEMP),
-- which would let every kt_* role log in there and create temp objects. Only the
-- bootstrap superuser needs them (P0-30, PR #5 follow-up 2).
REVOKE ALL ON DATABASE postgres FROM PUBLIC;
REVOKE ALL ON DATABASE template1 FROM PUBLIC;

\connect :"db_name"

ALTER SCHEMA public OWNER TO kt_owner;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO kt_app, kt_webhook, kt_worker, kt_comp_operator;

-- Functions are executable by PUBLIC by default; SECURITY DEFINER functions must be
-- granted explicitly by the migration that creates them.
ALTER DEFAULT PRIVILEGES FOR ROLE kt_owner REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
