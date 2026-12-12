-- Supports the daily billed-call count across every AI usage outcome.

-- +goose Up
CREATE INDEX ai_usage_user_created_idx ON ai_usage (user_id, created_at);

-- +goose Down
DROP INDEX ai_usage_user_created_idx;
