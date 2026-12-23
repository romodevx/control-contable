-- Contract step of the M7 reconcile rework (M7 epic gate M1). Migrations 0100, 0500,
-- 0600 and 1200 were expand-only and left these behind; no code reads them:
--
--   subscription_reconcile_users(text,interval,uuid,integer)   replaced by
--       subscription_reconcile_candidates (0500, 0600, 1200)
--   subscriptions_daily_sweep_idx      the 0100 user_id keyset sweep
--   subscriptions_stalest_active_idx   the 0500 last_full_read_at order
--   subscriptions_attempt_active_idx   the 0600 active-only order, replaced by
--                                      subscriptions_attempt_holder_idx (1200)
--
-- Safe in one step: module_subscriptions has never shipped (it is OFF everywhere and no
-- shared environment runs a worker that calls the old function), so no running binary
-- depends on any of them. For the same reason the indexes are dropped inside the
-- migration's transaction rather than CONCURRENTLY: the table is empty in every
-- deployed database, and lock_timeout bounds the wait. The Down recreates all four.

-- +goose Up

SET LOCAL lock_timeout = '5s';

-- Only the owner may drop a function; kt_owner does not inherit the definer.
SET LOCAL ROLE kt_worker_definer;
DROP FUNCTION subscription_reconcile_users(text,interval,uuid,integer);
RESET ROLE;

DROP INDEX subscriptions_daily_sweep_idx;
DROP INDEX subscriptions_stalest_active_idx;
DROP INDEX subscriptions_attempt_active_idx;

-- +goose Down

SET LOCAL lock_timeout = '5s';

CREATE INDEX subscriptions_attempt_active_idx ON subscriptions (last_attempt_at NULLS FIRST, user_id)
  WHERE state = 'active';
CREATE INDEX subscriptions_stalest_active_idx ON subscriptions (last_full_read_at NULLS FIRST, user_id)
  WHERE state = 'active';
CREATE INDEX subscriptions_daily_sweep_idx ON subscriptions (user_id)
  WHERE state = 'active';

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

-- As in 0100: EXECUTE granted while kt_owner owns the function, then handed to the
-- NOLOGIN definer (which needs CREATE on the schema for the ALTER OWNER only).
REVOKE ALL ON FUNCTION subscription_reconcile_users(text,interval,uuid,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION subscription_reconcile_users(text,interval,uuid,integer) TO kt_worker;
GRANT CREATE ON SCHEMA public TO kt_worker_definer;
ALTER FUNCTION subscription_reconcile_users(text,interval,uuid,integer) OWNER TO kt_worker_definer;
REVOKE CREATE ON SCHEMA public FROM kt_worker_definer;
