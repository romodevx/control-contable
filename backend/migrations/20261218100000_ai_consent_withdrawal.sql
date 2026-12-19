-- Preserve AI consent history while allowing users to withdraw and later re-accept.

-- +goose Up
ALTER TABLE ai_consents ADD COLUMN withdrawn_at timestamptz;

ALTER TABLE ai_consents DROP CONSTRAINT ai_consents_pkey;
CREATE UNIQUE INDEX ai_consents_one_active_version_idx
  ON ai_consents (user_id, version)
  WHERE withdrawn_at IS NULL;

-- Intent: a user can only withdraw their own consent. WITH CHECK forbids clearing
-- withdrawn_at, so restoring consent always takes a new acceptance row.
CREATE POLICY ai_consents_update_own ON ai_consents FOR UPDATE TO cc_app
  USING (user_id = (SELECT app_user_id()) AND withdrawn_at IS NULL)
  WITH CHECK (user_id = (SELECT app_user_id()) AND withdrawn_at IS NOT NULL);
GRANT UPDATE (withdrawn_at) ON ai_consents TO cc_app;

-- +goose Down
-- Rolling back loses withdrawal state or cannot restore the old key when
-- (user_id, version) history repeats. Never delete consent history to make it fit.
-- +goose StatementBegin
DO $$
BEGIN
  -- The migration owner is still subject to FORCE RLS. Disable it only inside
  -- goose's transaction so the history checks see every row atomically.
  ALTER TABLE ai_consents NO FORCE ROW LEVEL SECURITY;

  IF EXISTS (SELECT 1 FROM ai_consents WHERE withdrawn_at IS NOT NULL) THEN
    RAISE EXCEPTION 'ai_consent_withdrawal down: withdrawn consent history exists; roll forward instead';
  END IF;

  ALTER TABLE ai_consents ADD CONSTRAINT ai_consents_pkey PRIMARY KEY (user_id, version);
EXCEPTION WHEN unique_violation THEN
  RAISE EXCEPTION 'ai_consent_withdrawal down: repeated (user_id, version) consent history exists; roll forward instead';
END
$$;
-- +goose StatementEnd
ALTER TABLE ai_consents FORCE ROW LEVEL SECURITY;
REVOKE UPDATE (withdrawn_at) ON ai_consents FROM cc_app;
DROP POLICY ai_consents_update_own ON ai_consents;
DROP INDEX ai_consents_one_active_version_idx;
ALTER TABLE ai_consents DROP COLUMN withdrawn_at;
