-- Enforce one RevenueCat subscription holder across pro entitlements.

-- +goose NO TRANSACTION
-- +goose Up

CREATE UNIQUE INDEX CONCURRENTLY entitlements_pro_subscription_key
  ON entitlements (rc_original_transaction_id)
  WHERE kind = 'pro';

COMMENT ON COLUMN entitlements.rc_original_transaction_id IS
  'RevenueCat stable subscription id; globally unique among pro entitlements.';

-- +goose Down

DROP INDEX CONCURRENTLY IF EXISTS entitlements_pro_subscription_key;
COMMENT ON COLUMN entitlements.rc_original_transaction_id IS NULL;
