-- RevenueCat shared read budget for the worker and webhook roles (M7-2, ADR-0019 D8).
--
-- The D8 budget lives in rate_limit_buckets (ADR-0005) under four scopes: the global
-- self-cap revenuecat_v2 and the class shares revenuecat_v2_sync, _sweep and
-- _reserved (webhook + reconcile). rate_limit_take is SECURITY INVOKER, so a role
-- needs EXECUTE plus the table privileges and RLS policies it uses. cc_app already
-- holds them (20261013170000). This expand-only migration lets:
--   cc_worker  take revenuecat_v2, revenuecat_v2_sweep and revenuecat_v2_reserved
--              (daily sweep and backlog / near-expiry reconcile);
--   cc_webhook take revenuecat_v2 and revenuecat_v2_reserved (webhook processing).
-- Each policy is limited to the role's own scopes, so neither role can read or spend
-- an auth bucket or another class's share. rate_limit_reset is not granted: the
-- budget never resets a bucket. No DELETE, as for cc_app.

-- +goose Up
CREATE POLICY rate_limit_buckets_worker_select ON rate_limit_buckets FOR SELECT TO cc_worker
  USING (scope IN ('revenuecat_v2', 'revenuecat_v2_sweep', 'revenuecat_v2_reserved'));
CREATE POLICY rate_limit_buckets_worker_insert ON rate_limit_buckets FOR INSERT TO cc_worker
  WITH CHECK (scope IN ('revenuecat_v2', 'revenuecat_v2_sweep', 'revenuecat_v2_reserved'));
CREATE POLICY rate_limit_buckets_worker_update ON rate_limit_buckets FOR UPDATE TO cc_worker
  USING (scope IN ('revenuecat_v2', 'revenuecat_v2_sweep', 'revenuecat_v2_reserved'))
  WITH CHECK (scope IN ('revenuecat_v2', 'revenuecat_v2_sweep', 'revenuecat_v2_reserved'));

CREATE POLICY rate_limit_buckets_webhook_select ON rate_limit_buckets FOR SELECT TO cc_webhook
  USING (scope IN ('revenuecat_v2', 'revenuecat_v2_reserved'));
CREATE POLICY rate_limit_buckets_webhook_insert ON rate_limit_buckets FOR INSERT TO cc_webhook
  WITH CHECK (scope IN ('revenuecat_v2', 'revenuecat_v2_reserved'));
CREATE POLICY rate_limit_buckets_webhook_update ON rate_limit_buckets FOR UPDATE TO cc_webhook
  USING (scope IN ('revenuecat_v2', 'revenuecat_v2_reserved'))
  WITH CHECK (scope IN ('revenuecat_v2', 'revenuecat_v2_reserved'));

GRANT SELECT, INSERT ON rate_limit_buckets TO cc_worker, cc_webhook;
GRANT UPDATE (tat) ON rate_limit_buckets TO cc_worker, cc_webhook;
GRANT EXECUTE ON FUNCTION rate_limit_take(text, bytea, timestamptz, interval, integer) TO cc_worker, cc_webhook;

-- +goose Down
REVOKE EXECUTE ON FUNCTION rate_limit_take(text, bytea, timestamptz, interval, integer) FROM cc_worker, cc_webhook;
REVOKE UPDATE (tat) ON rate_limit_buckets FROM cc_worker, cc_webhook;
REVOKE SELECT, INSERT ON rate_limit_buckets FROM cc_worker, cc_webhook;
DROP POLICY rate_limit_buckets_webhook_update ON rate_limit_buckets;
DROP POLICY rate_limit_buckets_webhook_insert ON rate_limit_buckets;
DROP POLICY rate_limit_buckets_webhook_select ON rate_limit_buckets;
DROP POLICY rate_limit_buckets_worker_update ON rate_limit_buckets;
DROP POLICY rate_limit_buckets_worker_insert ON rate_limit_buckets;
DROP POLICY rate_limit_buckets_worker_select ON rate_limit_buckets;
