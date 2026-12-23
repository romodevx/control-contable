-- M7-1.1 subscription state, minimized RevenueCat inbox, and entitlement audit.

-- +goose Up

SET LOCAL lock_timeout = '5s';

-- Bootstrap owns role creation; migrations only verify the constrained roles.
-- +goose StatementBegin
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname='kt_comp_admin' AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls AND NOT rolinherit AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication) THEN
    RAISE EXCEPTION 'kt_comp_admin is missing or privileged';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname='kt_audit_definer' AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls AND NOT rolinherit AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication) THEN
    RAISE EXCEPTION 'kt_audit_definer is missing or privileged';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members WHERE roleid='kt_comp_admin'::regrole AND member='kt_owner'::regrole AND set_option AND NOT inherit_option) THEN
    RAISE EXCEPTION 'kt_owner must be able to SET ROLE kt_comp_admin';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members WHERE roleid='kt_audit_definer'::regrole AND member='kt_owner'::regrole AND set_option AND NOT inherit_option) THEN
    RAISE EXCEPTION 'kt_owner must be able to SET ROLE kt_audit_definer';
  END IF;
END
$$;
-- +goose StatementEnd

CREATE TABLE subscriptions (
  user_id uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  state text NOT NULL CHECK (state IN ('none','active','grace_period','billing_retry','paused','expired')),
  product_id text,
  period text CHECK (period IS NULL OR period IN ('weekly','monthly','yearly')),
  store text CHECK (store IS NULL OR store IN ('app_store','play_store')),
  environment text CHECK (environment IS NULL OR environment IN ('production','sandbox')),
  rc_subscription_id text,
  expires_at timestamptz,
  will_renew boolean NOT NULL DEFAULT false,
  management_url text CHECK (management_url IS NULL OR length(management_url) <= 2048),
  rc_state_at timestamptz NOT NULL,
  last_sync_key_hash bytea CHECK (last_sync_key_hash IS NULL OR length(last_sync_key_hash)=32),
  last_full_read_at timestamptz,
  last_synced_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT subscriptions_none_has_no_plan CHECK (
    state <> 'none' OR (product_id IS NULL AND store IS NULL AND environment IS NULL AND rc_subscription_id IS NULL AND expires_at IS NULL AND NOT will_renew)
  ),
  CONSTRAINT subscriptions_non_none_has_expiry CHECK (state = 'none' OR expires_at IS NOT NULL)
);
COMMENT ON TABLE subscriptions IS 'One per-user mirror of the latest RevenueCat customer read; RevenueCat remains authoritative.';
CREATE TRIGGER subscriptions_set_updated_at BEFORE UPDATE ON subscriptions
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
ALTER TABLE subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE subscriptions FORCE ROW LEVEL SECURITY;
CREATE POLICY subscriptions_app_read_own ON subscriptions FOR SELECT TO kt_app
  USING (user_id = (SELECT app_user_id()));
CREATE POLICY subscriptions_webhook_select_own ON subscriptions FOR SELECT TO kt_webhook
  USING (user_id = (SELECT app_user_id()));
CREATE POLICY subscriptions_webhook_insert_own ON subscriptions FOR INSERT TO kt_webhook
  WITH CHECK (user_id = (SELECT app_user_id()));
CREATE POLICY subscriptions_webhook_update_own ON subscriptions FOR UPDATE TO kt_webhook
  USING (user_id = (SELECT app_user_id())) WITH CHECK (user_id = (SELECT app_user_id()));
CREATE POLICY subscriptions_webhook_delete_own ON subscriptions FOR DELETE TO kt_webhook
  USING (user_id = (SELECT app_user_id()));
CREATE POLICY subscriptions_worker_definer_read ON subscriptions FOR SELECT TO kt_worker_definer USING (true);
GRANT SELECT ON subscriptions TO kt_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON subscriptions TO kt_webhook;
CREATE INDEX subscriptions_reconcile_idx ON subscriptions (expires_at)
  WHERE state IN ('active','grace_period','billing_retry');
-- Daily sweep (ADR-0019 D3 d): a cursor over user_id across active rows.
CREATE INDEX subscriptions_daily_sweep_idx ON subscriptions (user_id)
  WHERE state = 'active';

CREATE TABLE revenuecat_events (
  event_id text PRIMARY KEY CHECK (length(event_id) BETWEEN 1 AND 128),
  type text NOT NULL,
  environment text NOT NULL CHECK (environment IN ('SANDBOX','PRODUCTION')),
  app_user_id text NOT NULL,
  user_ids uuid[] NOT NULL DEFAULT '{}',
  event_at timestamptz NOT NULL,
  projection jsonb NOT NULL CHECK (pg_column_size(projection) <= 16384),
  body_sha256 bytea NOT NULL CHECK (length(body_sha256)=32),
  received_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz,
  next_attempt_at timestamptz,
  attempts smallint NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  outcome text CHECK (outcome IS NULL OR outcome IN ('processed','superseded','skipped_test','skipped_environment','skipped_anonymous','skipped_unknown_user','conflict_multi_user','failed_upstream'))
);
COMMENT ON TABLE revenuecat_events IS 'Allowlisted RevenueCat webhook projection and body digest; raw webhook bodies are never stored.';
COMMENT ON COLUMN revenuecat_events.body_sha256 IS 'SHA-256 of the HMAC-verified raw request bytes; the raw body is not retained.';
CREATE INDEX revenuecat_events_backlog_idx ON revenuecat_events (next_attempt_at)
  WHERE processed_at IS NULL;
CREATE INDEX revenuecat_events_user_ids_idx ON revenuecat_events USING gin (user_ids);
-- Service-only inbox: no user read path. RLS is still ENABLE + FORCE (P0-28) with
-- role-gated policies, so a stray grant to any other role reads nothing.
ALTER TABLE revenuecat_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE revenuecat_events FORCE ROW LEVEL SECURITY;
CREATE POLICY revenuecat_events_webhook_select ON revenuecat_events FOR SELECT TO kt_webhook USING (true);
CREATE POLICY revenuecat_events_webhook_insert ON revenuecat_events FOR INSERT TO kt_webhook WITH CHECK (true);
CREATE POLICY revenuecat_events_webhook_update ON revenuecat_events FOR UPDATE TO kt_webhook USING (true) WITH CHECK (true);
CREATE POLICY revenuecat_events_purge_select ON revenuecat_events FOR SELECT TO kt_worker_definer USING (true);
CREATE POLICY revenuecat_events_purge_delete ON revenuecat_events FOR DELETE TO kt_worker_definer USING (true);
REVOKE ALL ON revenuecat_events FROM PUBLIC, kt_app, kt_worker;
GRANT SELECT, INSERT ON revenuecat_events TO kt_webhook;
GRANT UPDATE (user_ids, processed_at, next_attempt_at, attempts, outcome) ON revenuecat_events TO kt_webhook;

CREATE TABLE entitlement_audit (
  id uuid PRIMARY KEY DEFAULT uuidv7(),
  at timestamptz NOT NULL DEFAULT now(),
  action text NOT NULL CHECK (action IN ('granted','updated','revoked')),
  kind text NOT NULL CHECK (kind IN ('pro','comp')),
  user_id uuid NOT NULL,
  until timestamptz,
  operator text NOT NULL,
  source text NOT NULL CHECK (source IN ('comp_cli','revenuecat','account_deletion')),
  reason text CHECK (reason IS NULL OR length(reason) BETWEEN 3 AND 200)
);
COMMENT ON TABLE entitlement_audit IS 'Append-only audit of pro and comp entitlement changes; no user foreign key so evidence survives account deletion.';
CREATE INDEX entitlement_audit_user_at_idx ON entitlement_audit (user_id, at);
-- Append-only: ENABLE + FORCE with role-gated policies. Only kt_audit_definer writes;
-- its UPDATE policy admits only the redaction of the current user's reasons (C1 in the
-- database, under the function's own guard). Operators read through kt_comp_admin.
ALTER TABLE entitlement_audit ENABLE ROW LEVEL SECURITY;
ALTER TABLE entitlement_audit FORCE ROW LEVEL SECURITY;
CREATE POLICY entitlement_audit_definer_insert ON entitlement_audit FOR INSERT TO kt_audit_definer WITH CHECK (true);
CREATE POLICY entitlement_audit_definer_select ON entitlement_audit FOR SELECT TO kt_audit_definer USING (true);
CREATE POLICY entitlement_audit_definer_redact ON entitlement_audit FOR UPDATE TO kt_audit_definer
  USING (user_id = (SELECT app_user_id()))
  WITH CHECK (user_id = (SELECT app_user_id()) AND reason = 'redacted');
CREATE POLICY entitlement_audit_definer_purge ON entitlement_audit FOR DELETE TO kt_audit_definer USING (true);
CREATE POLICY entitlement_audit_comp_admin_read ON entitlement_audit FOR SELECT TO kt_comp_admin USING (true);
REVOKE ALL ON entitlement_audit FROM PUBLIC, kt_app, kt_webhook, kt_worker;
GRANT SELECT ON entitlement_audit TO kt_comp_admin;

-- Definer privileges: the narrowest columns each SECURITY DEFINER body touches.
GRANT USAGE ON SCHEMA public TO kt_audit_definer;
GRANT INSERT ON entitlement_audit TO kt_audit_definer;
GRANT SELECT (user_id, reason, at), UPDATE (reason), DELETE ON entitlement_audit TO kt_audit_definer;
GRANT SELECT (user_id, state, expires_at) ON subscriptions TO kt_worker_definer;
GRANT SELECT (user_id, kind) ON entitlements TO kt_worker_definer;
GRANT SELECT (user_ids, app_user_id, projection, received_at), DELETE ON revenuecat_events TO kt_worker_definer;
GRANT EXECUTE ON FUNCTION app_user_id() TO kt_worker_definer, kt_audit_definer;
CREATE POLICY entitlements_worker_definer_read ON entitlements FOR SELECT TO kt_worker_definer USING (true);

-- Operator comp writes: only comp rows of the user named by app.current_user_id.
CREATE POLICY entitlements_comp_admin ON entitlements FOR ALL TO kt_comp_admin
  USING (user_id = (SELECT app_user_id()) AND kind='comp')
  WITH CHECK (user_id = (SELECT app_user_id()) AND kind='comp');
GRANT SELECT ON entitlements TO kt_comp_admin;
GRANT INSERT (user_id,kind,source,starts_at,ends_at) ON entitlements TO kt_comp_admin;
GRANT UPDATE (starts_at,ends_at) ON entitlements TO kt_comp_admin;
GRANT DELETE ON entitlements TO kt_comp_admin;
GRANT USAGE ON SCHEMA public TO kt_comp_admin;
GRANT EXECUTE ON FUNCTION app_user_id() TO kt_comp_admin;

-- +goose StatementBegin
CREATE FUNCTION entitlements_audit_write() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  row_kind text;
  row_user uuid;
  row_until timestamptz;
  audit_action text;
  audit_source text;
  audit_reason text;
BEGIN
  row_kind := CASE WHEN TG_OP = 'DELETE' THEN OLD.kind ELSE NEW.kind END;
  IF row_kind NOT IN ('pro','comp') THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;
  row_user := CASE WHEN TG_OP = 'DELETE' THEN OLD.user_id ELSE NEW.user_id END;
  row_until := CASE WHEN TG_OP = 'DELETE' THEN OLD.ends_at ELSE NEW.ends_at END;
  audit_action := CASE WHEN TG_OP = 'INSERT' THEN 'granted' WHEN TG_OP = 'DELETE' THEN 'revoked' ELSE 'updated' END;
  audit_source := COALESCE(NULLIF(current_setting('app.audit_source', true), ''),
    CASE WHEN TG_OP = 'DELETE' THEN 'account_deletion' WHEN row_kind = 'pro' THEN 'revenuecat' ELSE NULL END);
  audit_reason := NULLIF(current_setting('app.audit_reason', true), '');
  IF audit_source IS NULL OR audit_source NOT IN ('comp_cli','revenuecat','account_deletion') THEN
    RAISE EXCEPTION 'an entitlement audit source is required' USING ERRCODE = '23514';
  END IF;
  IF row_kind = 'comp' AND audit_source = 'comp_cli' AND (audit_reason IS NULL OR length(audit_reason) NOT BETWEEN 3 AND 200) THEN
    RAISE EXCEPTION 'comp changes require an audit reason between 3 and 200 characters' USING ERRCODE = '23514';
  END IF;
  INSERT INTO public.entitlement_audit(action,kind,user_id,"until",operator,source,reason)
  VALUES (audit_action,row_kind,row_user,row_until,session_user,audit_source,audit_reason);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION purge_revenuecat_events(p_days integer) RETURNS integer
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE removed integer;
BEGIN
  IF p_days IS NULL OR p_days < 90 THEN RAISE EXCEPTION 'retention must be at least 90 days'; END IF;
  DELETE FROM public.revenuecat_events WHERE received_at < now() - make_interval(days => p_days);
  GET DIAGNOSTICS removed = ROW_COUNT;
  RETURN removed;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION purge_revenuecat_events_for_user(p_user_id uuid) RETURNS integer
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE removed integer;
BEGIN
  IF p_user_id IS DISTINCT FROM public.app_user_id() THEN
    RAISE EXCEPTION 'user-scoped purge may target only the current user' USING ERRCODE='42501';
  END IF;
  DELETE FROM public.revenuecat_events e
  WHERE p_user_id = ANY(e.user_ids)
     OR e.app_user_id = p_user_id::text
     OR e.projection->>'original_app_user_id' = p_user_id::text
     OR COALESCE(e.projection->'aliases','[]'::jsonb) @> to_jsonb(ARRAY[p_user_id::text])
     OR COALESCE(e.projection->'transferred_from','[]'::jsonb) @> to_jsonb(ARRAY[p_user_id::text])
     OR COALESCE(e.projection->'transferred_to','[]'::jsonb) @> to_jsonb(ARRAY[p_user_id::text]);
  GET DIAGNOSTICS removed = ROW_COUNT;
  RETURN removed;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION redact_entitlement_audit_for_user(p_user_id uuid) RETURNS integer
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE changed integer;
BEGIN
  IF p_user_id IS DISTINCT FROM public.app_user_id() THEN
    RAISE EXCEPTION 'user-scoped redaction may target only the current user' USING ERRCODE='42501';
  END IF;
  UPDATE public.entitlement_audit SET reason='redacted' WHERE user_id=p_user_id AND reason IS NOT NULL;
  GET DIAGNOSTICS changed = ROW_COUNT;
  RETURN changed;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION purge_entitlement_audit(p_days integer) RETURNS integer
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE removed integer;
BEGIN
  IF p_days IS NULL OR p_days < 730 THEN RAISE EXCEPTION 'audit retention must be at least 730 days'; END IF;
  DELETE FROM public.entitlement_audit WHERE at < now() - make_interval(days => p_days);
  GET DIAGNOSTICS removed = ROW_COUNT;
  RETURN removed;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION subscription_reconcile_users(p_mode text, p_horizon interval, p_after uuid, p_limit integer)
  RETURNS uuid[] LANGUAGE plpgsql STABLE SECURITY DEFINER
  SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE result uuid[];
BEGIN
  IF p_mode NOT IN ('near_expiry','reenable','sweep') OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'invalid reconcile mode or limit';
  END IF;
  IF p_mode = 'near_expiry' THEN
    SELECT COALESCE(array_agg(s.user_id ORDER BY s.expires_at), '{}') INTO result
      FROM (SELECT user_id, expires_at FROM public.subscriptions
            WHERE state IN ('active','grace_period','billing_retry') AND expires_at <= now()+COALESCE(p_horizon, interval '0')
            ORDER BY expires_at LIMIT p_limit) s;
  ELSIF p_mode = 'reenable' THEN
    -- After a flag re-enable: every non-none row once, keyset over user_id.
    SELECT COALESCE(array_agg(s.user_id ORDER BY s.user_id), '{}') INTO result
      FROM (SELECT s.user_id FROM public.subscriptions s
            WHERE s.state <> 'none' AND (p_after IS NULL OR s.user_id>p_after)
            ORDER BY s.user_id LIMIT p_limit) s;
  ELSE
    -- Daily sweep: active rows with a pro entitlement, keyset over user_id so one cursor
    -- spreads the day's reads evenly (ADR-0019 D3 d).
    SELECT COALESCE(array_agg(s.user_id ORDER BY s.user_id), '{}') INTO result
      FROM (SELECT s.user_id FROM public.subscriptions s
            WHERE s.state='active' AND (p_after IS NULL OR s.user_id>p_after)
              AND EXISTS (SELECT 1 FROM public.entitlements e WHERE e.user_id=s.user_id AND e.kind='pro')
            ORDER BY s.user_id LIMIT p_limit) s;
  END IF;
  RETURN result;
END
$$;
-- +goose StatementEnd

-- Audit on every pro / comp change. A combined INSERT OR UPDATE OR DELETE trigger cannot
-- use WHEN on NEW or OLD, so the function filters kind itself. Created while kt_owner
-- still owns the function: EXECUTE is checked at CREATE TRIGGER time only.
CREATE TRIGGER entitlements_audit AFTER INSERT OR UPDATE OR DELETE ON entitlements
  FOR EACH ROW EXECUTE FUNCTION entitlements_audit_write();

-- EXECUTE: granted while kt_owner still owns the functions; ALTER OWNER then rewrites
-- the grantor to the new owner. The trigger function has no EXECUTE grant at all.
REVOKE ALL ON FUNCTION
  entitlements_audit_write(),
  purge_revenuecat_events(integer),
  purge_revenuecat_events_for_user(uuid),
  redact_entitlement_audit_for_user(uuid),
  purge_entitlement_audit(integer),
  subscription_reconcile_users(text,interval,uuid,integer)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION purge_revenuecat_events_for_user(uuid), redact_entitlement_audit_for_user(uuid) TO kt_app;
GRANT EXECUTE ON FUNCTION
  purge_revenuecat_events(integer),
  purge_entitlement_audit(integer),
  subscription_reconcile_users(text,interval,uuid,integer)
  TO kt_worker;

-- Hand the functions to their NOLOGIN definers. ALTER OWNER needs the new owner to hold
-- CREATE on the schema: lent for these statements only.
GRANT CREATE ON SCHEMA public TO kt_audit_definer, kt_worker_definer;
ALTER FUNCTION entitlements_audit_write() OWNER TO kt_audit_definer;
ALTER FUNCTION redact_entitlement_audit_for_user(uuid) OWNER TO kt_audit_definer;
ALTER FUNCTION purge_entitlement_audit(integer) OWNER TO kt_audit_definer;
ALTER FUNCTION purge_revenuecat_events(integer) OWNER TO kt_worker_definer;
ALTER FUNCTION purge_revenuecat_events_for_user(uuid) OWNER TO kt_worker_definer;
ALTER FUNCTION subscription_reconcile_users(text,interval,uuid,integer) OWNER TO kt_worker_definer;
REVOKE CREATE ON SCHEMA public FROM kt_audit_definer, kt_worker_definer;

-- +goose Down

-- Dropping a function takes its owner (and drops its ACL); kt_owner does not inherit
-- the definers, so it acts as each one.
DROP TRIGGER entitlements_audit ON entitlements;
SET LOCAL ROLE kt_worker_definer;
DROP FUNCTION subscription_reconcile_users(text,interval,uuid,integer);
DROP FUNCTION purge_revenuecat_events_for_user(uuid);
DROP FUNCTION purge_revenuecat_events(integer);
RESET ROLE;
SET LOCAL ROLE kt_audit_definer;
DROP FUNCTION purge_entitlement_audit(integer);
DROP FUNCTION redact_entitlement_audit_for_user(uuid);
DROP FUNCTION entitlements_audit_write();
RESET ROLE;
DROP POLICY entitlements_comp_admin ON entitlements;
DROP POLICY entitlements_worker_definer_read ON entitlements;
-- REVOKE ALL on a table also removes its column-level grants.
REVOKE ALL ON entitlements FROM kt_comp_admin, kt_worker_definer;
REVOKE EXECUTE ON FUNCTION app_user_id() FROM kt_worker_definer, kt_audit_definer, kt_comp_admin;
REVOKE USAGE ON SCHEMA public FROM kt_comp_admin, kt_audit_definer;
DROP TABLE entitlement_audit;
DROP TABLE revenuecat_events;
DROP TABLE subscriptions;
