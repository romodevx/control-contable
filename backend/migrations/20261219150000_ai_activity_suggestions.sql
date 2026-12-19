-- LG-2.4: add activity usage metering and allow activity-scoped idempotency keys.
-- Suggestion descriptions and responses remain transient and are never persisted.

-- +goose Up
SET LOCAL lock_timeout = '5s';

ALTER TABLE ai_usage
  ADD CONSTRAINT ai_usage_kind_activity_check
  CHECK (kind IN ('extract', 'advise', 'activity')) NOT VALID;
ALTER TABLE ai_usage VALIDATE CONSTRAINT ai_usage_kind_activity_check;
ALTER TABLE ai_usage DROP CONSTRAINT ai_usage_kind_check;
ALTER TABLE ai_usage
  ADD COLUMN prompt_version text NOT NULL DEFAULT '',
  ADD CONSTRAINT ai_usage_prompt_version_length CHECK (char_length(prompt_version) <= 64);

ALTER TABLE ai_idempotency_keys
  ADD CONSTRAINT ai_idempotency_keys_kind_activity_check
  CHECK (kind IN ('extract', 'advise', 'activity')) NOT VALID;
ALTER TABLE ai_idempotency_keys VALIDATE CONSTRAINT ai_idempotency_keys_kind_activity_check;
ALTER TABLE ai_idempotency_keys DROP CONSTRAINT ai_idempotency_keys_kind_check;

-- +goose Down
-- Rollback is data-losing for activity suggestions: these transient-feature
-- usage and key rows cannot remain after the kind constraint is narrowed.
DELETE FROM ai_idempotency_keys WHERE kind = 'activity';
DELETE FROM ai_usage WHERE kind = 'activity';

ALTER TABLE ai_idempotency_keys
  ADD CONSTRAINT ai_idempotency_keys_kind_check
  CHECK (kind IN ('extract', 'advise')) NOT VALID;
ALTER TABLE ai_idempotency_keys VALIDATE CONSTRAINT ai_idempotency_keys_kind_check;
ALTER TABLE ai_idempotency_keys DROP CONSTRAINT ai_idempotency_keys_kind_activity_check;

ALTER TABLE ai_usage
  ADD CONSTRAINT ai_usage_kind_check
  CHECK (kind IN ('extract', 'advise')) NOT VALID;
ALTER TABLE ai_usage VALIDATE CONSTRAINT ai_usage_kind_check;
ALTER TABLE ai_usage DROP CONSTRAINT ai_usage_kind_activity_check;
ALTER TABLE ai_usage DROP CONSTRAINT ai_usage_prompt_version_length;
ALTER TABLE ai_usage DROP COLUMN prompt_version;
