-- Security review M7-4 I1: the audit trigger counted untrimmed characters, so a comp
-- change with a reason of three spaces passed when the comp CLI was bypassed. The
-- minimum now counts the trimmed reason, as the CLI does; the maximum is unchanged.
-- Same owner, search_path and body as 20261220000700 otherwise.

-- +goose Up

SET LOCAL lock_timeout = '5s';

GRANT CREATE ON SCHEMA public TO cc_audit_definer;
SET LOCAL ROLE cc_audit_definer;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION entitlements_audit_write() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  row_kind text;
  row_user uuid;
  row_until timestamptz;
  audit_action text;
  requested_source text;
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
  requested_source := NULLIF(current_setting('app.audit_source', true), '');
  audit_reason := NULLIF(current_setting('app.audit_reason', true), '');

  IF TG_OP = 'DELETE' AND NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = row_user) THEN
    -- The users row is gone: the account deletion cascade. No caller setting changes it.
    audit_source := 'account_deletion';
    audit_reason := NULL;
  ELSIF row_kind = 'comp' THEN
    IF requested_source IS NOT NULL AND requested_source <> 'comp_cli' THEN
      RAISE EXCEPTION 'comp changes are recorded as comp_cli' USING ERRCODE = '23514';
    END IF;
    audit_source := 'comp_cli';
    IF audit_reason IS NULL OR length(btrim(audit_reason)) < 3 OR length(audit_reason) > 200 THEN
      RAISE EXCEPTION 'comp changes require an audit reason between 3 and 200 characters' USING ERRCODE = '23514';
    END IF;
  ELSE
    IF requested_source IS NOT NULL AND requested_source <> 'revenuecat' THEN
      RAISE EXCEPTION 'pro changes are recorded as revenuecat' USING ERRCODE = '23514';
    END IF;
    audit_source := 'revenuecat';
    audit_reason := NULL;
  END IF;

  INSERT INTO public.entitlement_audit(action,kind,user_id,"until",operator,source,reason)
  VALUES (audit_action,row_kind,row_user,row_until,session_user,audit_source,audit_reason);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM cc_audit_definer;

-- +goose Down

SET LOCAL lock_timeout = '5s';

GRANT CREATE ON SCHEMA public TO cc_audit_definer;
SET LOCAL ROLE cc_audit_definer;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION entitlements_audit_write() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  row_kind text;
  row_user uuid;
  row_until timestamptz;
  audit_action text;
  requested_source text;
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
  requested_source := NULLIF(current_setting('app.audit_source', true), '');
  audit_reason := NULLIF(current_setting('app.audit_reason', true), '');

  IF TG_OP = 'DELETE' AND NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = row_user) THEN
    -- The users row is gone: the account deletion cascade. No caller setting changes it.
    audit_source := 'account_deletion';
    audit_reason := NULL;
  ELSIF row_kind = 'comp' THEN
    IF requested_source IS NOT NULL AND requested_source <> 'comp_cli' THEN
      RAISE EXCEPTION 'comp changes are recorded as comp_cli' USING ERRCODE = '23514';
    END IF;
    audit_source := 'comp_cli';
    IF audit_reason IS NULL OR length(audit_reason) NOT BETWEEN 3 AND 200 THEN
      RAISE EXCEPTION 'comp changes require an audit reason between 3 and 200 characters' USING ERRCODE = '23514';
    END IF;
  ELSE
    IF requested_source IS NOT NULL AND requested_source <> 'revenuecat' THEN
      RAISE EXCEPTION 'pro changes are recorded as revenuecat' USING ERRCODE = '23514';
    END IF;
    audit_source := 'revenuecat';
    audit_reason := NULL;
  END IF;

  INSERT INTO public.entitlement_audit(action,kind,user_id,"until",operator,source,reason)
  VALUES (audit_action,row_kind,row_user,row_until,session_user,audit_source,audit_reason);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM cc_audit_definer;
