-- AI privacy notice acceptance and short-lived request-key claims.
-- Persist only consent versions and SHA-256 key digests; never request content or raw keys.

-- +goose Up
CREATE TABLE ai_consents (
  user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  version text NOT NULL CHECK (char_length(version) BETWEEN 1 AND 32),
  accepted_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, version)
);

ALTER TABLE ai_consents ENABLE ROW LEVEL SECURITY;
ALTER TABLE ai_consents FORCE ROW LEVEL SECURITY;
CREATE POLICY ai_consents_select_own ON ai_consents FOR SELECT TO cc_app
  USING (user_id = (SELECT app_user_id()));
CREATE POLICY ai_consents_insert_own ON ai_consents FOR INSERT TO cc_app
  WITH CHECK (user_id = (SELECT app_user_id()));
GRANT SELECT, INSERT ON ai_consents TO cc_app;

CREATE TABLE ai_idempotency_keys (
  user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('extract', 'advise')),
  key_hash bytea NOT NULL CHECK (octet_length(key_hash) = 32),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, kind, key_hash)
);
CREATE INDEX ai_idempotency_keys_created_at_idx ON ai_idempotency_keys (created_at);

ALTER TABLE ai_idempotency_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE ai_idempotency_keys FORCE ROW LEVEL SECURITY;
CREATE POLICY ai_idempotency_keys_select_own ON ai_idempotency_keys FOR SELECT TO cc_app
  USING (user_id = (SELECT app_user_id()));
CREATE POLICY ai_idempotency_keys_insert_own ON ai_idempotency_keys FOR INSERT TO cc_app
  WITH CHECK (user_id = (SELECT app_user_id()));
CREATE POLICY ai_idempotency_keys_delete_own ON ai_idempotency_keys FOR DELETE TO cc_app
  USING (user_id = (SELECT app_user_id()));
GRANT SELECT, INSERT, DELETE ON ai_idempotency_keys TO cc_app;

-- +goose Down
DROP TABLE ai_idempotency_keys;
DROP TABLE ai_consents;
