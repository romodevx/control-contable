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
  USING (user_id = (SELECT app_user_id()))
  WITH CHECK (user_id = (SELECT app_user_id()) AND withdrawn_at IS NOT NULL);
GRANT UPDATE (withdrawn_at) ON ai_consents TO cc_app;

-- +goose Down
-- Rolling back needs the old (user_id, version) primary key, but a user who
-- withdrew and accepted the same version again owns two rows. Deleting consent
-- history to make the key fit is never acceptable, so refuse instead. (FORCE RLS
-- hides rows from a plain SELECT here, so the key build itself detects them.)
-- +goose StatementBegin
DO $$
BEGIN
  ALTER TABLE ai_consents ADD CONSTRAINT ai_consents_pkey PRIMARY KEY (user_id, version);
EXCEPTION WHEN unique_violation THEN
  RAISE EXCEPTION 'ai_consent_withdrawal down: repeated (user_id, version) consent history exists; roll forward instead';
END
$$;
-- +goose StatementEnd
REVOKE UPDATE (withdrawn_at) ON ai_consents FROM cc_app;
DROP POLICY ai_consents_update_own ON ai_consents;
DROP INDEX ai_consents_one_active_version_idx;
ALTER TABLE ai_consents DROP COLUMN withdrawn_at;
