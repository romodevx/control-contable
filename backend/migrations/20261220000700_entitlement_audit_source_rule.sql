-- Security review M7-1 F1 (M7-4.3): the entitlement audit source is no longer a free
-- caller setting that can route around the reason rule.
--
--   * account_deletion is recorded only for a DELETE whose users row is already gone
--     (the deleteMe cascade), whatever app.audit_source says, and with no reason;
--   * any other comp change is an operator change: the source is comp_cli (unset is
--     read as comp_cli, anything else is refused) and the 3-200 character reason is
--     required, so a reasonless or "account_deletion" comp revocation of a live account
--     is refused (23514);
--   * any other pro change is RevenueCat's: the source is revenuecat (unset is read as
--     revenuecat, comp_cli or account_deletion is refused).
--
-- The trigger function reads users.id to tell the cascade apart, through a column grant
-- and a read-only policy for its NOLOGIN owner.

-- +goose Up

SET LOCAL lock_timeout = '5s';

CREATE POLICY users_audit_definer_ids ON users FOR SELECT TO cc_audit_definer USING (true);
GRANT SELECT (id) ON users TO cc_audit_definer;

-- Replacing keeps the owner (cc_audit_definer), the trigger and the ACL; only the owner
-- may, and it needs CREATE on the schema: lent for this statement only.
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
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM cc_audit_definer;
REVOKE SELECT (id) ON users FROM cc_audit_definer;
DROP POLICY users_audit_definer_ids ON users;
