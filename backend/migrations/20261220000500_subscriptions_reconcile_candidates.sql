-- M7-3 review fixes (security review M7-3 B2 / L1 / L4, code review MAJOR 2-3): the
-- reconcile job's candidate lists come from the database alone, stalest first, so a
-- restarted worker loses no progress and a failed read stays at the head.
--
--   subscription_reconcile_candidates(mode, horizon, since, limit)   kt_worker
--     sweep        active rows holding pro, by last_full_read_at NULLS FIRST, user_id:
--                  ceil(active/288) per 5-minute run re-reads every holder within 24 h
--                  (each read moves the user to the back).
--     near_expiry  access ending within the horizon, or ended within the last 24 h
--                  while renewing; not fully read within the hour; stalest first, so
--                  rows stuck in billing retry cannot fill the batch.
--     reenable     every non-none row not fully read since `since` (the instant
--                  module_subscriptions was last turned ON), stalest first.
--
-- Expand-only: subscription_reconcile_users and subscriptions_daily_sweep_idx stay
-- until a later contract migration drops them (the previous worker binary calls the
-- old function during a rollout). Migration 1300 is that contract step.

-- +goose Up

SET LOCAL lock_timeout = '5s';

GRANT SELECT (will_renew) ON subscriptions TO kt_worker_definer;

-- The sweep's order (B2). The table is new and unreleased, so a plain CREATE INDEX
-- inside the migration's transaction takes its lock on an empty table only.
CREATE INDEX subscriptions_stalest_active_idx ON subscriptions (last_full_read_at NULLS FIRST, user_id)
  WHERE state = 'active';

-- +goose StatementBegin
CREATE FUNCTION subscription_reconcile_candidates(p_mode text, p_horizon interval, p_since timestamptz, p_limit integer)
  RETURNS uuid[] LANGUAGE plpgsql STABLE SECURITY DEFINER
  SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE result uuid[];
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'limit must be between 1 and 1000' USING ERRCODE = '22023';
  END IF;
  IF p_mode = 'sweep' THEN
    SELECT COALESCE(array_agg(c.user_id ORDER BY c.last_full_read_at NULLS FIRST, c.user_id), '{}') INTO result
      FROM (SELECT s.user_id, s.last_full_read_at FROM public.subscriptions s
             WHERE s.state = 'active'
               AND EXISTS (SELECT 1 FROM public.entitlements e WHERE e.user_id = s.user_id AND e.kind = 'pro')
             ORDER BY s.last_full_read_at NULLS FIRST, s.user_id LIMIT p_limit) c;
  ELSIF p_mode = 'near_expiry' THEN
    IF p_horizon IS NULL OR p_horizon < interval '0' OR p_horizon > interval '24 hours' THEN
      RAISE EXCEPTION 'horizon must be between 0 and 24 hours' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(c.user_id ORDER BY c.last_full_read_at NULLS FIRST, c.user_id), '{}') INTO result
      FROM (SELECT s.user_id, s.last_full_read_at FROM public.subscriptions s
             WHERE s.state IN ('active','grace_period','billing_retry')
               AND s.expires_at BETWEEN now() - interval '24 hours' AND now() + p_horizon
               AND (s.expires_at > now() OR s.will_renew)
               AND (s.last_full_read_at IS NULL OR s.last_full_read_at < now() - interval '1 hour')
             ORDER BY s.last_full_read_at NULLS FIRST, s.user_id LIMIT p_limit) c;
  ELSIF p_mode = 'reenable' THEN
    IF p_since IS NULL THEN
      RAISE EXCEPTION 'reenable needs the instant the module came back' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(c.user_id ORDER BY c.last_full_read_at NULLS FIRST, c.user_id), '{}') INTO result
      FROM (SELECT s.user_id, s.last_full_read_at FROM public.subscriptions s
             WHERE s.state <> 'none'
               AND (s.last_full_read_at IS NULL OR s.last_full_read_at < p_since)
             ORDER BY s.last_full_read_at NULLS FIRST, s.user_id LIMIT p_limit) c;
  ELSE
    RAISE EXCEPTION 'invalid reconcile mode' USING ERRCODE = '22023';
  END IF;
  RETURN result;
END
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION subscription_reconcile_candidates(text, interval, timestamptz, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION subscription_reconcile_candidates(text, interval, timestamptz, integer) TO kt_worker;

GRANT CREATE ON SCHEMA public TO kt_worker_definer;
ALTER FUNCTION subscription_reconcile_candidates(text, interval, timestamptz, integer) OWNER TO kt_worker_definer;
REVOKE CREATE ON SCHEMA public FROM kt_worker_definer;

-- +goose Down

SET LOCAL lock_timeout = '5s';

SET LOCAL ROLE kt_worker_definer;
DROP FUNCTION subscription_reconcile_candidates(text, interval, timestamptz, integer);
RESET ROLE;
DROP INDEX subscriptions_stalest_active_idx;
REVOKE SELECT (will_renew) ON subscriptions FROM kt_worker_definer;
