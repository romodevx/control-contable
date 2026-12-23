-- Security review M7-3 N1: a user whose RevenueCat read keeps failing stayed first in
-- the stalest-first lists and, at ceil(active/288) reads per run, stalled the sweep for
-- everyone. Each failed reconcile read now stamps last_attempt_at (and counts
-- read_failures, reset by the next stored read); the lists order by the attempt, so a
-- failing user moves to the back and is still retried every pass.
--
--   subscriptions.last_attempt_at  the later of the last stored full read and the last
--                                  failed reconcile read (backfilled from
--                                  last_full_read_at).
--   subscriptions.read_failures    consecutive failed reconcile reads.
--
-- Expand-only: subscriptions_stalest_active_idx stays until a contract migration
-- (1300 drops it).

-- +goose Up

SET LOCAL lock_timeout = '5s';

ALTER TABLE subscriptions
  ADD COLUMN last_attempt_at timestamptz,
  ADD COLUMN read_failures integer NOT NULL DEFAULT 0 CONSTRAINT subscriptions_read_failures_non_negative CHECK (read_failures >= 0);
-- The table is new and unreleased: the backfill touches a handful of rows at most.
UPDATE subscriptions SET last_attempt_at = last_full_read_at WHERE last_attempt_at IS NULL;

GRANT SELECT (last_attempt_at) ON subscriptions TO kt_worker_definer;

CREATE INDEX subscriptions_attempt_active_idx ON subscriptions (last_attempt_at NULLS FIRST, user_id)
  WHERE state = 'active';

-- Replacing keeps the owner (kt_worker_definer) and its grants; only the owner may, and
-- it needs CREATE on the schema: lent for this statement only.
GRANT CREATE ON SCHEMA public TO kt_worker_definer;
SET LOCAL ROLE kt_worker_definer;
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
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM kt_worker_definer;

-- +goose Down

SET LOCAL lock_timeout = '5s';

GRANT CREATE ON SCHEMA public TO kt_worker_definer;
SET LOCAL ROLE kt_worker_definer;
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
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM kt_worker_definer;
DROP INDEX subscriptions_attempt_active_idx;
REVOKE SELECT (last_attempt_at) ON subscriptions FROM kt_worker_definer;
ALTER TABLE subscriptions DROP COLUMN read_failures, DROP COLUMN last_attempt_at;
