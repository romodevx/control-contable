-- +goose Up

-- LG-1.5 has not been deployed to dev; rule_legal_refs is empty in every environment.
-- The version-scoped column can therefore be made NOT NULL without a backfill.
ALTER TABLE rule_legal_refs
  ADD COLUMN corpus_version_id uuid NOT NULL REFERENCES corpus_versions (id) ON DELETE RESTRICT,
  ADD COLUMN confidence text NOT NULL DEFAULT 'low',
  DROP CONSTRAINT rule_legal_refs_pkey,
  ADD CONSTRAINT rule_legal_refs_pkey PRIMARY KEY
    (corpus_version_id, regime_code, person_type, category_code, passage_key),
  ADD CONSTRAINT rule_legal_refs_confidence CHECK (confidence IN ('low', 'reviewed'));

COMMENT ON COLUMN rule_legal_refs.corpus_version_id IS
  'Corpus release owning this rule map; references are never shared across releases.';
COMMENT ON COLUMN rule_legal_refs.confidence IS
  'Persisted review state used by the CPA approval gate.';
CREATE INDEX rule_legal_refs_advisor_lookup_idx
  ON rule_legal_refs (corpus_version_id, regime_code, person_type, category_code);

ALTER TABLE corpus_versions ADD COLUMN approval_note text;
COMMENT ON COLUMN corpus_versions.approval_note IS
  'Durable CPA audit note, including any low-confidence approval override.';

-- Match the draft-only write invariant for passages and documents. Lock the parent
-- version row so a concurrent lifecycle transition cannot race a reference write.
-- +goose StatementBegin
CREATE FUNCTION enforce_rule_legal_refs_draft_write() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  version_id uuid;
  version_status text;
BEGIN
  version_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.corpus_version_id ELSE NEW.corpus_version_id END;
  SELECT status INTO version_status
    FROM corpus_versions WHERE id = version_id FOR UPDATE;
  IF version_status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'rule legal refs may only be written while their corpus version is draft';
  END IF;
  IF TG_OP = 'UPDATE' AND OLD.corpus_version_id IS DISTINCT FROM NEW.corpus_version_id THEN
    SELECT status INTO version_status
      FROM corpus_versions WHERE id = OLD.corpus_version_id FOR UPDATE;
    IF version_status IS DISTINCT FROM 'draft' THEN
      RAISE EXCEPTION 'rule legal refs may only be written while their corpus version is draft';
    END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER rule_legal_refs_draft_write BEFORE INSERT OR UPDATE OR DELETE ON rule_legal_refs
  FOR EACH ROW EXECUTE FUNCTION enforce_rule_legal_refs_draft_write();

-- +goose Down

DROP TRIGGER rule_legal_refs_draft_write ON rule_legal_refs;
DROP FUNCTION enforce_rule_legal_refs_draft_write();
DROP INDEX rule_legal_refs_advisor_lookup_idx;
ALTER TABLE corpus_versions DROP COLUMN approval_note;
ALTER TABLE rule_legal_refs
  DROP CONSTRAINT rule_legal_refs_confidence,
  DROP CONSTRAINT rule_legal_refs_pkey,
  DROP COLUMN corpus_version_id,
  DROP COLUMN confidence,
  ADD CONSTRAINT rule_legal_refs_pkey PRIMARY KEY (regime_code, person_type, category_code, passage_key);
