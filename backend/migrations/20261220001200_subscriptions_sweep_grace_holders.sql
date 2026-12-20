-- Security review M7 L1: the daily sweep re-reads every pro holder, not only active
-- rows. A grace_period holder keeps pro until the grace deadline (up to 30 days past
-- the period end), beyond the near-expiry horizon, so a refund or chargeback whose
-- every delivery is lost used to keep pro until that deadline; it is now revoked
-- within about 24 h. The sweep's pacing and lag (subscription_sweep_stats) count the
-- same set. billing_retry rows hold no pro (RevenueCat gives no access), so the
-- EXISTS on a pro entitlement still filters them out.
--
-- The new partial index replaces subscriptions_attempt_active_idx, which the contract
-- migration after this one drops. The table is new and unreleased, so a plain CREATE
-- INDEX inside the migration's transaction locks an empty table only.

-- +goose Up

SET LOCAL lock_timeout = '5s';

CREATE INDEX subscriptions_attempt_holder_idx ON subscriptions (last_attempt_at NULLS FIRST, user_id)
  WHERE state IN ('active','grace_period');

-- Replacing keeps each function's owner (cc_worker_definer) and its grants; only the
-- owner may, and it needs CREATE on the schema: lent for these statements only.
GRANT CREATE ON SCHEMA public TO cc_worker_definer;
SET LOCAL ROLE cc_worker_definer;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION subscription_reconcile_candidates(p_mode text, p_horizon interval, p_since timestamptz, p_limit integer)
  RETURNS uuid[] LANGUAGE plpgsql STABLE SECURITY DEFINER
  SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE result uuid[];
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'limit must be between 1 and 1000' USING ERRCODE = '22023';
  END IF;
  IF p_mode = 'sweep' THEN
    SELECT COALESCE(array_agg(c.user_id ORDER BY c.last_attempt_at NULLS FIRST, c.user_id), '{}') INTO result
      FROM (SELECT s.user_id, s.last_attempt_at FROM public.subscriptions s
             WHERE s.state IN ('active','grace_period')
               AND EXISTS (SELECT 1 FROM public.entitlements e WHERE e.user_id = s.user_id AND e.kind = 'pro')
             ORDER BY s.last_attempt_at NULLS FIRST, s.user_id LIMIT p_limit) c;
  ELSIF p_mode = 'near_expiry' THEN
    IF p_horizon IS NULL OR p_horizon < interval '0' OR p_horizon > interval '24 hours' THEN
      RAISE EXCEPTION 'horizon must be between 0 and 24 hours' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(c.user_id ORDER BY c.last_attempt_at NULLS FIRST, c.user_id), '{}') INTO result
      FROM (SELECT s.user_id, s.last_attempt_at FROM public.subscriptions s
             WHERE s.state IN ('active','grace_period','billing_retry')
               AND s.expires_at BETWEEN now() - interval '24 hours' AND now() + p_horizon
               AND (s.expires_at > now() OR s.will_renew)
               AND (s.last_attempt_at IS NULL OR s.last_attempt_at < now() - interval '1 hour')
             ORDER BY s.last_attempt_at NULLS FIRST, s.user_id LIMIT p_limit) c;
  ELSIF p_mode = 'reenable' THEN
    IF p_since IS NULL THEN
      RAISE EXCEPTION 'reenable needs the instant the module came back' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(c.user_id ORDER BY c.last_attempt_at NULLS FIRST, c.user_id), '{}') INTO result
      FROM (SELECT s.user_id, s.last_attempt_at FROM public.subscriptions s
             WHERE s.state <> 'none'
               AND (s.last_full_read_at IS NULL OR s.last_full_read_at < p_since)
             ORDER BY s.last_attempt_at NULLS FIRST, s.user_id LIMIT p_limit) c;
  ELSE
    RAISE EXCEPTION 'invalid reconcile mode' USING ERRCODE = '22023';
  END IF;
  RETURN result;
END
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION subscription_sweep_stats(OUT active integer, OUT oldest_read_at timestamptz)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
  SELECT count(*)::integer, min(s.last_full_read_at)
    FROM public.subscriptions s
   WHERE s.state IN ('active','grace_period')
     AND EXISTS (SELECT 1 FROM public.entitlements e WHERE e.user_id = s.user_id AND e.kind = 'pro')
$$;
-- +goose StatementEnd
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM cc_worker_definer;

-- +goose Down

SET LOCAL lock_timeout = '5s';

GRANT CREATE ON SCHEMA public TO cc_worker_definer;
SET LOCAL ROLE cc_worker_definer;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION subscription_reconcile_candidates(p_mode text, p_horizon interval, p_since timestamptz, p_limit integer)
  RETURNS uuid[] LANGUAGE plpgsql STABLE SECURITY DEFINER
  SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE result uuid[];
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'limit must be between 1 and 1000' USING ERRCODE = '22023';
  END IF;
  IF p_mode = 'sweep' THEN
    SELECT COALESCE(array_agg(c.user_id ORDER BY c.last_attempt_at NULLS FIRST, c.user_id), '{}') INTO result
      FROM (SELECT s.user_id, s.last_attempt_at FROM public.subscriptions s
             WHERE s.state = 'active'
               AND EXISTS (SELECT 1 FROM public.entitlements e WHERE e.user_id = s.user_id AND e.kind = 'pro')
             ORDER BY s.last_attempt_at NULLS FIRST, s.user_id LIMIT p_limit) c;
  ELSIF p_mode = 'near_expiry' THEN
    IF p_horizon IS NULL OR p_horizon < interval '0' OR p_horizon > interval '24 hours' THEN
      RAISE EXCEPTION 'horizon must be between 0 and 24 hours' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(c.user_id ORDER BY c.last_attempt_at NULLS FIRST, c.user_id), '{}') INTO result
      FROM (SELECT s.user_id, s.last_attempt_at FROM public.subscriptions s
             WHERE s.state IN ('active','grace_period','billing_retry')
               AND s.expires_at BETWEEN now() - interval '24 hours' AND now() + p_horizon
               AND (s.expires_at > now() OR s.will_renew)
               AND (s.last_attempt_at IS NULL OR s.last_attempt_at < now() - interval '1 hour')
             ORDER BY s.last_attempt_at NULLS FIRST, s.user_id LIMIT p_limit) c;
  ELSIF p_mode = 'reenable' THEN
    IF p_since IS NULL THEN
      RAISE EXCEPTION 'reenable needs the instant the module came back' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(c.user_id ORDER BY c.last_attempt_at NULLS FIRST, c.user_id), '{}') INTO result
      FROM (SELECT s.user_id, s.last_attempt_at FROM public.subscriptions s
             WHERE s.state <> 'none'
               AND (s.last_full_read_at IS NULL OR s.last_full_read_at < p_since)
             ORDER BY s.last_attempt_at NULLS FIRST, s.user_id LIMIT p_limit) c;
  ELSE
    RAISE EXCEPTION 'invalid reconcile mode' USING ERRCODE = '22023';
  END IF;
  RETURN result;
END
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION subscription_sweep_stats(OUT active integer, OUT oldest_read_at timestamptz)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
  SELECT count(*)::integer, min(s.last_full_read_at)
    FROM public.subscriptions s
   WHERE s.state = 'active'
     AND EXISTS (SELECT 1 FROM public.entitlements e WHERE e.user_id = s.user_id AND e.kind = 'pro')
$$;
-- +goose StatementEnd
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM cc_worker_definer;
DROP INDEX subscriptions_attempt_holder_idx;
