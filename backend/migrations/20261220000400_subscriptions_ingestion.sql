-- M7-3 ingestion definers and inbox hardening (PLAN-subscriptions M7-3.2 / M7-3.4,
-- ADR-0019 D2 / D3, security review M7-1 F5 / F6). Expand-only.
--
--   subscription_existing_users(uuid[])  cc_webhook: which of a pulled customer's ids
--                                        (id + aliases) are our users, for the
--                                        multi-user rule; cc_webhook has no read on users.
--   subscription_pro_holder(text)        cc_webhook: the user holding pro for a RevenueCat
--                                        subscription id, re-pulled before a grant retry.
--   subscription_sweep_stats()           cc_worker: active pro count (sweep pacing) and the
--                                        oldest last_full_read_at (sweep lag).
-- Each returns ids or counts only and is owned by the NOLOGIN cc_worker_definer.

-- +goose Up

SET LOCAL lock_timeout = '5s';

GRANT SELECT (rc_original_transaction_id) ON entitlements TO cc_worker_definer;
GRANT SELECT (last_full_read_at) ON subscriptions TO cc_worker_definer;

-- +goose StatementBegin
CREATE FUNCTION subscription_existing_users(p_ids uuid[]) RETURNS uuid[]
  LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE result uuid[];
BEGIN
  IF p_ids IS NULL OR cardinality(p_ids) > 100 THEN
    RAISE EXCEPTION 'between 0 and 100 ids are required' USING ERRCODE = '22023';
  END IF;
  SELECT COALESCE(array_agg(u.id ORDER BY u.id), '{}') INTO result
    FROM public.users u WHERE u.id = ANY(p_ids);
  RETURN result;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION subscription_pro_holder(p_subscription_id text) RETURNS uuid
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
  SELECT e.user_id FROM public.entitlements e
   WHERE e.kind = 'pro' AND e.rc_original_transaction_id = p_subscription_id
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION subscription_sweep_stats(OUT active integer, OUT oldest_read_at timestamptz)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
  SELECT count(*)::integer, min(s.last_full_read_at)
    FROM public.subscriptions s
   WHERE s.state = 'active'
     AND EXISTS (SELECT 1 FROM public.entitlements e WHERE e.user_id = s.user_id AND e.kind = 'pro')
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION
  subscription_existing_users(uuid[]),
  subscription_pro_holder(text),
  subscription_sweep_stats()
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION subscription_existing_users(uuid[]), subscription_pro_holder(text) TO cc_webhook;
GRANT EXECUTE ON FUNCTION subscription_sweep_stats() TO cc_worker;

GRANT CREATE ON SCHEMA public TO cc_worker_definer;
ALTER FUNCTION subscription_existing_users(uuid[]) OWNER TO cc_worker_definer;
ALTER FUNCTION subscription_pro_holder(text) OWNER TO cc_worker_definer;
ALTER FUNCTION subscription_sweep_stats() OWNER TO cc_worker_definer;
REVOKE CREATE ON SCHEMA public FROM cc_worker_definer;

-- F5: the projection holds only the ADR-0019 D4 allowlist (the Go allowlist stays the
-- primary control; this one stops a regression from persisting anything else).
ALTER TABLE revenuecat_events ADD CONSTRAINT revenuecat_events_projection_allowlist CHECK (
  jsonb_typeof(projection) = 'object'
  AND projection - ARRAY[
    'id','type','environment','app_user_id','original_app_user_id','aliases',
    'transferred_from','transferred_to','event_timestamp_ms','expiration_at_ms',
    'purchased_at_ms','grace_period_expiration_at_ms','product_id','entitlement_ids',
    'store','period_type','cancel_reason','expiration_reason'
  ]::text[] = '{}'::jsonb
);

-- F6: one RevenueCat subscription id, one spelling. entitlements has no pro rows yet.
ALTER TABLE entitlements ADD CONSTRAINT entitlements_pro_subscription_id_trimmed CHECK (
  kind <> 'pro' OR rc_original_transaction_id = btrim(rc_original_transaction_id)
);

-- +goose Down

ALTER TABLE entitlements DROP CONSTRAINT entitlements_pro_subscription_id_trimmed;
ALTER TABLE revenuecat_events DROP CONSTRAINT revenuecat_events_projection_allowlist;
SET LOCAL ROLE cc_worker_definer;
DROP FUNCTION subscription_sweep_stats();
DROP FUNCTION subscription_pro_holder(text);
DROP FUNCTION subscription_existing_users(uuid[]);
RESET ROLE;
REVOKE SELECT (last_full_read_at) ON subscriptions FROM cc_worker_definer;
REVOKE SELECT (rc_original_transaction_id) ON entitlements FROM cc_worker_definer;
