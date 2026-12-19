-- AI-assisted capture (M10): metadata-only metering for quota accounting and cost reporting.
-- Documents, prompts, extracted values and model responses are never stored here.
-- Sources: docs/project-specs/MODULE-aiassist.md §§2.4, 6, 8.2 and docs/adr/0016-ai-metering-and-quotas.md.
-- Prerequisites (module_incomes, module_expenses) are declared in
-- internal/platform/flags/prerequisites.go, the single source read by the flag gate and admin API.

-- +goose Up
INSERT INTO feature_flags (key, description) VALUES
  ('module_aiassist', 'M10 AI-assisted capture');

INSERT INTO flag_preset_flags (preset_name, flag_key) VALUES
  ('demo_core', 'module_aiassist'),
  ('demo_monetization', 'module_aiassist'),
  ('demo_full', 'module_aiassist');

UPDATE flag_presets
SET description = 'Core flow: auth, taxpayers, incomes, expenses, tax engine, dashboard + AI-assisted capture'
WHERE name = 'demo_core';
UPDATE flag_presets
SET description = 'All modules M1-M9 + annual + AI-assisted capture'
WHERE name = 'demo_full';

CREATE TABLE ai_usage (
  id                uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id           uuid        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  kind              text        NOT NULL CHECK (kind IN ('extract', 'advise')),
  model             text        NOT NULL CHECK (char_length(model) <= 64),
  input_tokens      integer     NOT NULL CHECK (input_tokens >= 0),
  output_tokens     integer     NOT NULL CHECK (output_tokens >= 0),
  cache_read_tokens integer     NOT NULL DEFAULT 0 CHECK (cache_read_tokens >= 0),
  cost_micro_usd    bigint      NOT NULL CHECK (cost_micro_usd >= 0),
  outcome           text        NOT NULL CHECK (outcome IN ('ok', 'not_readable', 'refused', 'error')),
  request_id        text,
  created_at        timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE ai_usage IS
  'Metadata-only AI usage ledger; never store document content, prompts or model responses (MODULE-aiassist 8.2).';
-- Serves the quota count: successful rows of one kind for one user, optionally since month start.
CREATE INDEX ai_usage_quota_idx ON ai_usage (user_id, kind, created_at) WHERE outcome = 'ok';

ALTER TABLE ai_usage ENABLE ROW LEVEL SECURITY;
ALTER TABLE ai_usage FORCE ROW LEVEL SECURITY;
CREATE POLICY ai_usage_select_own ON ai_usage FOR SELECT TO cc_app
  USING (user_id = (SELECT app_user_id()));
CREATE POLICY ai_usage_insert_own ON ai_usage FOR INSERT TO cc_app
  WITH CHECK (user_id = (SELECT app_user_id()));
-- Append-only: cc_app has no UPDATE / DELETE policy or table privilege. User deletion cascades
-- through users -> ai_usage. No taxpayer_id: quota is per user, and a taxpayer link would have to
-- cascade (account-deletion guard), letting a user reset quota by deleting a taxpayer.
GRANT SELECT, INSERT ON ai_usage TO cc_app;

-- +goose Down
DROP TABLE ai_usage;
UPDATE flag_presets
SET description = 'Core flow: auth, taxpayers, incomes, expenses, tax engine, dashboard'
WHERE name = 'demo_core';
UPDATE flag_presets
SET description = 'All modules M1-M9 + annual'
WHERE name = 'demo_full';
DELETE FROM feature_flags WHERE key = 'module_aiassist';
