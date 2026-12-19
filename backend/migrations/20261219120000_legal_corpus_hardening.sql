-- LG-1 gate hardening: bind approvals to canonical content and close corpus access gaps.

-- +goose Up

ALTER TABLE corpus_versions ADD COLUMN content_digest text;
ALTER TABLE corpus_versions ADD CONSTRAINT corpus_versions_content_digest_format
  CHECK (content_digest IS NULL OR content_digest ~ '^[0-9a-f]{64}$');
ALTER TABLE corpus_passages ADD CONSTRAINT corpus_passages_text_sha256
  CHECK (content_sha256 = encode(sha256(convert_to(text, 'UTF8')), 'hex'));

-- The loader does not delete documents or passages. It replaces refs only when
-- verifying an idempotent draft reload; DELETE is retained for refs only.
REVOKE DELETE ON corpus_versions, corpus_documents, corpus_passages FROM cc_legal_loader;
REVOKE UPDATE ON corpus_passages, rule_legal_refs FROM cc_legal_loader;

-- The loader is a standalone NOLOGIN role: it is never granted membership in another role.
-- +goose StatementBegin
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members WHERE member = 'cc_legal_loader'::regrole) THEN
    RAISE EXCEPTION 'cc_legal_loader must not be a member of any role';
  END IF;
END
$$;
-- +goose StatementEnd

-- App readers may see only active corpus releases.
DROP POLICY corpus_versions_app_read ON corpus_versions;
DROP POLICY corpus_documents_app_read ON corpus_documents;
DROP POLICY corpus_passages_app_read ON corpus_passages;
DROP POLICY rule_legal_refs_app_read ON rule_legal_refs;
CREATE POLICY corpus_versions_app_read ON corpus_versions FOR SELECT TO cc_app
  USING (status = 'active');
CREATE POLICY corpus_documents_app_read ON corpus_documents FOR SELECT TO cc_app
  USING (EXISTS (SELECT 1 FROM corpus_versions v WHERE v.id = corpus_version_id AND v.status = 'active'));
-- Passages keep a constant policy: a correlated EXISTS would make the policy a security
-- barrier, and the full-text `@@` operator is not leakproof, so the GIN index could no
-- longer be used (TestSearch_usesGINIndexOnRealisticCorpus). Draft passages stay
-- unreachable for cc_app because every read joins corpus_documents and corpus_versions,
-- whose policies above admit only the active version.
CREATE POLICY corpus_passages_app_read ON corpus_passages FOR SELECT TO cc_app
  USING (true);
CREATE POLICY rule_legal_refs_app_read ON rule_legal_refs FOR SELECT TO cc_app
  USING (EXISTS (SELECT 1 FROM corpus_versions v WHERE v.id = corpus_version_id AND v.status = 'active'));

-- Approval evidence and the digest are write-once after their first non-NULL value.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION enforce_corpus_version_lifecycle() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'draft' OR NEW.approved_at IS NOT NULL OR NEW.approved_by IS NOT NULL OR NEW.approval_note IS NOT NULL THEN
      RAISE EXCEPTION 'corpus versions must be created as unapproved drafts';
    END IF;
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    IF OLD.status <> 'draft' THEN
      RAISE EXCEPTION 'only a draft corpus version may be deleted';
    END IF;
    RETURN OLD;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.fiscal_year IS DISTINCT FROM OLD.fiscal_year
     OR NEW.version IS DISTINCT FROM OLD.version OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'corpus version identity and creation metadata are immutable';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
    (OLD.status = 'draft' AND NEW.status = 'approved') OR
    (OLD.status = 'approved' AND NEW.status = 'active') OR
    (OLD.status = 'active' AND NEW.status = 'retired')
  ) THEN
    RAISE EXCEPTION 'invalid corpus version status transition: % -> %', OLD.status, NEW.status;
  END IF;
  IF NEW.status = 'approved' AND NEW.content_digest IS NULL THEN
    RAISE EXCEPTION 'corpus content digest is required for approval';
  END IF;
  IF (OLD.approved_at IS NOT NULL AND NEW.approved_at IS DISTINCT FROM OLD.approved_at)
     OR (OLD.approved_by IS NOT NULL AND NEW.approved_by IS DISTINCT FROM OLD.approved_by) THEN
    RAISE EXCEPTION 'corpus approval metadata is immutable';
  END IF;
  IF NEW.approval_note IS DISTINCT FROM OLD.approval_note AND NOT (
    OLD.status = 'draft' AND NEW.status = 'approved' AND OLD.approval_note IS NULL
  ) THEN
    RAISE EXCEPTION 'corpus approval metadata is immutable';
  END IF;
  IF OLD.content_digest IS NOT NULL AND NEW.content_digest IS DISTINCT FROM OLD.content_digest THEN
    RAISE EXCEPTION 'corpus content digest is immutable once set';
  END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd

-- +goose Down

DROP TRIGGER corpus_versions_lifecycle ON corpus_versions;
-- Restore the pre-hardening lifecycle body so migration rollback preserves the prior schema contract.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION enforce_corpus_version_lifecycle() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'draft' OR NEW.approved_at IS NOT NULL OR NEW.approved_by IS NOT NULL THEN
      RAISE EXCEPTION 'corpus versions must be created as unapproved drafts';
    END IF;
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    IF OLD.status <> 'draft' THEN RAISE EXCEPTION 'only a draft corpus version may be deleted'; END IF;
    RETURN OLD;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.fiscal_year IS DISTINCT FROM OLD.fiscal_year
     OR NEW.version IS DISTINCT FROM OLD.version OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'corpus version identity and creation metadata are immutable';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
    (OLD.status = 'draft' AND NEW.status = 'approved') OR
    (OLD.status = 'approved' AND NEW.status = 'active') OR
    (OLD.status = 'active' AND NEW.status = 'retired')
  ) THEN
    RAISE EXCEPTION 'invalid corpus version status transition: % -> %', OLD.status, NEW.status;
  END IF;
  IF OLD.status <> 'draft' OR NEW.status <> 'approved' THEN
    IF NEW.approved_at IS DISTINCT FROM OLD.approved_at OR NEW.approved_by IS DISTINCT FROM OLD.approved_by THEN
      RAISE EXCEPTION 'corpus approval metadata is immutable';
    END IF;
  END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER corpus_versions_lifecycle BEFORE INSERT OR UPDATE OR DELETE ON corpus_versions
  FOR EACH ROW EXECUTE FUNCTION enforce_corpus_version_lifecycle();
DROP POLICY rule_legal_refs_app_read ON rule_legal_refs;
DROP POLICY corpus_passages_app_read ON corpus_passages;
DROP POLICY corpus_documents_app_read ON corpus_documents;
DROP POLICY corpus_versions_app_read ON corpus_versions;
CREATE POLICY corpus_versions_app_read ON corpus_versions FOR SELECT TO cc_app USING (true);
CREATE POLICY corpus_documents_app_read ON corpus_documents FOR SELECT TO cc_app USING (true);
CREATE POLICY corpus_passages_app_read ON corpus_passages FOR SELECT TO cc_app USING (true);
CREATE POLICY rule_legal_refs_app_read ON rule_legal_refs FOR SELECT TO cc_app USING (true);
GRANT DELETE ON corpus_versions, corpus_documents, corpus_passages TO cc_legal_loader;
GRANT UPDATE ON corpus_passages, rule_legal_refs TO cc_legal_loader;
ALTER TABLE corpus_passages DROP CONSTRAINT corpus_passages_text_sha256;
ALTER TABLE corpus_versions DROP CONSTRAINT corpus_versions_content_digest_format;
ALTER TABLE corpus_versions DROP COLUMN content_digest;
