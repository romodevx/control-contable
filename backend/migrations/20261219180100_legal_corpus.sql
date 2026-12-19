-- LG-1.1: immutable, versioned public legal sources and CPA-curated references.
-- Public catalog convention: ENABLE + FORCE RLS; cc_app reads, cc_legal_loader writes.
-- cc_owner retains a migration-only policy because FORCE also applies to the table owner.

-- +goose Up

SET LOCAL lock_timeout = '5s';

-- Bootstrap creates this NOLOGIN, NOBYPASSRLS role and gives only cc_owner SET membership.
-- +goose StatementBegin
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles
    WHERE rolname = 'cc_legal_loader' AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
      AND NOT rolinherit AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication
  ) THEN
    RAISE EXCEPTION 'role cc_legal_loader is missing or privileged'
      USING HINT = 'Create it in infra/local/postgres/bootstrap/roles.sql with the least-privilege posture.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_auth_members
    WHERE roleid = 'cc_legal_loader'::regrole AND member = 'cc_owner'::regrole
      AND set_option AND NOT inherit_option
  ) THEN
    RAISE EXCEPTION 'cc_owner must be a member of cc_legal_loader WITH INHERIT FALSE, SET TRUE';
  END IF;
END
$$;
-- +goose StatementEnd

CREATE TABLE corpus_versions (
  id           uuid        PRIMARY KEY DEFAULT uuidv7(),
  fiscal_year  smallint    NOT NULL,
  version      text        NOT NULL,
  status       text        NOT NULL DEFAULT 'draft',
  approved_at  timestamptz,
  approved_by  text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT corpus_versions_fiscal_year_range CHECK (fiscal_year BETWEEN 2000 AND 2200),
  CONSTRAINT corpus_versions_version_format CHECK (version ~ '^[0-9]{4}\.[0-9]+$'),
  CONSTRAINT corpus_versions_status_valid CHECK (status IN ('draft', 'approved', 'active', 'retired')),
  CONSTRAINT corpus_versions_year_matches_version CHECK (version LIKE fiscal_year::text || '.%'),
  CONSTRAINT corpus_versions_approval_required CHECK (
    (status = 'draft' AND approved_at IS NULL AND approved_by IS NULL) OR
    (status <> 'draft' AND approved_at IS NOT NULL AND approved_by IS NOT NULL AND btrim(approved_by) <> '')
  ),
  CONSTRAINT corpus_versions_year_version_key UNIQUE (fiscal_year, version)
);
COMMENT ON TABLE corpus_versions IS
  'Immutable legal corpus release per fiscal year and DOF update (LG-1.1).';
CREATE UNIQUE INDEX corpus_versions_one_active_per_year ON corpus_versions (fiscal_year) WHERE status = 'active';
CREATE TRIGGER corpus_versions_set_updated_at BEFORE UPDATE ON corpus_versions
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- A release's identifying metadata is immutable. Its status may advance exactly one
-- step at a time; an unapproved draft is the only version that can be deleted.
-- +goose StatementBegin
CREATE FUNCTION enforce_corpus_version_lifecycle() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'draft' OR NEW.approved_at IS NOT NULL OR NEW.approved_by IS NOT NULL THEN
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

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.fiscal_year IS DISTINCT FROM OLD.fiscal_year
     OR NEW.version IS DISTINCT FROM OLD.version
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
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

CREATE TABLE corpus_documents (
  id                uuid        PRIMARY KEY DEFAULT uuidv7(),
  corpus_version_id uuid        NOT NULL REFERENCES corpus_versions (id) ON DELETE RESTRICT,
  code              text        NOT NULL,
  publisher         text        NOT NULL,
  dof_date          date        NOT NULL,
  effective_from    date        NOT NULL,
  official_url      text        NOT NULL,
  source_sha256     text        NOT NULL,
  retrieved_at      timestamptz NOT NULL,
  created_at        timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT corpus_documents_code_format CHECK (code ~ '^[A-Z][A-Z0-9_]{0,31}$'),
  CONSTRAINT corpus_documents_publisher_present CHECK (btrim(publisher) <> ''),
  CONSTRAINT corpus_documents_url_https CHECK (official_url ~ '^https://[^[:space:]]+$'),
  CONSTRAINT corpus_documents_sha256_format CHECK (source_sha256 ~ '^[0-9a-f]{64}$'),
  CONSTRAINT corpus_documents_version_code_key UNIQUE (corpus_version_id, code)
);
COMMENT ON TABLE corpus_documents IS
  'Official source metadata and pinned source hash for a corpus release (LG-1.1).';

CREATE TABLE corpus_passages (
  id              uuid        PRIMARY KEY DEFAULT uuidv7(),
  document_id     uuid        NOT NULL REFERENCES corpus_documents (id) ON DELETE RESTRICT,
  passage_key     text        NOT NULL,
  reference       text        NOT NULL,
  ordinal         integer     NOT NULL,
  text            text        NOT NULL,
  normalized_text text        NOT NULL,
  content_sha256  text        NOT NULL,
  search_vector   tsvector GENERATED ALWAYS AS (to_tsvector('spanish'::regconfig, normalized_text)) STORED,
  created_at      timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT corpus_passages_key_format CHECK (passage_key ~ '^[A-Z][A-Z0-9_]*:[^[:space:]]+$'),
  CONSTRAINT corpus_passages_reference_present CHECK (btrim(reference) <> ''),
  CONSTRAINT corpus_passages_ordinal_positive CHECK (ordinal > 0),
  CONSTRAINT corpus_passages_text_present CHECK (btrim(text) <> '' AND btrim(normalized_text) <> ''),
  CONSTRAINT corpus_passages_sha256_format CHECK (content_sha256 ~ '^[0-9a-f]{64}$'),
  CONSTRAINT corpus_passages_document_key UNIQUE (document_id, passage_key),
  CONSTRAINT corpus_passages_document_ordinal_key UNIQUE (document_id, ordinal)
);
COMMENT ON TABLE corpus_passages IS
  'Stable article/fracción/inciso or RMF rule text with Spanish full-text index (LG-1.1).';
CREATE INDEX corpus_passages_search_vector_gin ON corpus_passages USING gin (search_vector);

-- Children are immutable once their release leaves draft, including for the loader role.
-- Triggers run with the caller's privileges, so FORCE RLS and the loader's table grants remain effective.
-- +goose StatementBegin
CREATE FUNCTION enforce_corpus_document_draft_write() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  version_id uuid;
  version_status text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    version_id := OLD.corpus_version_id;
  ELSE
    version_id := NEW.corpus_version_id;
  END IF;
  SELECT status INTO version_status FROM corpus_versions WHERE id = version_id FOR UPDATE;
  IF version_status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'documents may only be written while their corpus version is draft';
  END IF;
  IF TG_OP = 'UPDATE' AND OLD.corpus_version_id IS DISTINCT FROM NEW.corpus_version_id THEN
    SELECT status INTO version_status FROM corpus_versions WHERE id = OLD.corpus_version_id FOR UPDATE;
    IF version_status IS DISTINCT FROM 'draft' THEN
      RAISE EXCEPTION 'documents may only be written while their corpus version is draft';
    END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER corpus_documents_draft_write BEFORE INSERT OR UPDATE OR DELETE ON corpus_documents
  FOR EACH ROW EXECUTE FUNCTION enforce_corpus_document_draft_write();

-- +goose StatementBegin
CREATE FUNCTION enforce_corpus_passage_draft_write() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  doc_id uuid;
  version_status text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    doc_id := OLD.document_id;
  ELSE
    doc_id := NEW.document_id;
  END IF;
  SELECT v.status INTO version_status
    FROM corpus_documents d JOIN corpus_versions v ON v.id = d.corpus_version_id
    WHERE d.id = doc_id FOR UPDATE OF d, v;
  IF version_status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'passages may only be written while their corpus version is draft';
  END IF;
  IF TG_OP = 'UPDATE' AND OLD.document_id IS DISTINCT FROM NEW.document_id THEN
    SELECT v.status INTO version_status
      FROM corpus_documents d JOIN corpus_versions v ON v.id = d.corpus_version_id
      WHERE d.id = OLD.document_id FOR UPDATE OF d, v;
    IF version_status IS DISTINCT FROM 'draft' THEN
      RAISE EXCEPTION 'passages may only be written while their corpus version is draft';
    END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER corpus_passages_draft_write BEFORE INSERT OR UPDATE OR DELETE ON corpus_passages
  FOR EACH ROW EXECUTE FUNCTION enforce_corpus_passage_draft_write();

CREATE TABLE rule_legal_refs (
  regime_code  text        NOT NULL,
  person_type  text        NOT NULL,
  category_code text       NOT NULL,
  passage_key  text        NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT rule_legal_refs_passage_key_format CHECK (passage_key ~ '^[A-Z][A-Z0-9_]*:[^[:space:]]+$'),
  PRIMARY KEY (regime_code, person_type, category_code, passage_key),
  FOREIGN KEY (regime_code, person_type, category_code)
    REFERENCES category_regime_rules (regime_code, person_type, category_code) ON DELETE RESTRICT
);
COMMENT ON CONSTRAINT rule_legal_refs_passage_key_format ON rule_legal_refs IS
  'Article keys such as LISR:25 resolve to an exact passage or any child passage LISR:25:*; deeper keys require exact resolution.';
COMMENT ON TABLE rule_legal_refs IS
  'CPA-reviewed mapping from a tax-engine catalog rule to a stable legal passage key resolved per corpus version (LG-1.1).';
CREATE INDEX rule_legal_refs_passage_key_idx ON rule_legal_refs (passage_key);

-- Global public data is protected by roles, with RLS as defense in depth. The loader has
-- no grants or policies on user tables such as taxpayers or incomes.
GRANT USAGE ON SCHEMA public TO cc_legal_loader;
REVOKE ALL ON corpus_versions, corpus_documents, corpus_passages, rule_legal_refs FROM PUBLIC, cc_app, cc_worker, cc_webhook;
GRANT SELECT ON corpus_versions, corpus_documents, corpus_passages, rule_legal_refs TO cc_app;
-- The loader creates and fills draft versions; approval and activation are
-- cc_owner deploy steps (CPA sign-off), so it can't update status or approval
-- columns. UPDATE on updated_at alone exists only because the draft-write
-- triggers lock the version row (SELECT ... FOR UPDATE needs UPDATE on a column).
GRANT SELECT, INSERT, DELETE ON corpus_versions TO cc_legal_loader;
GRANT UPDATE (updated_at) ON corpus_versions TO cc_legal_loader;
GRANT SELECT, INSERT, UPDATE, DELETE ON corpus_documents, corpus_passages, rule_legal_refs TO cc_legal_loader;

ALTER TABLE corpus_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE corpus_versions FORCE ROW LEVEL SECURITY;
ALTER TABLE corpus_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE corpus_documents FORCE ROW LEVEL SECURITY;
ALTER TABLE corpus_passages ENABLE ROW LEVEL SECURITY;
ALTER TABLE corpus_passages FORCE ROW LEVEL SECURITY;
ALTER TABLE rule_legal_refs ENABLE ROW LEVEL SECURITY;
ALTER TABLE rule_legal_refs FORCE ROW LEVEL SECURITY;

CREATE POLICY corpus_versions_app_read ON corpus_versions FOR SELECT TO cc_app USING (true);
CREATE POLICY corpus_documents_app_read ON corpus_documents FOR SELECT TO cc_app USING (true);
CREATE POLICY corpus_passages_app_read ON corpus_passages FOR SELECT TO cc_app USING (true);
CREATE POLICY rule_legal_refs_app_read ON rule_legal_refs FOR SELECT TO cc_app USING (true);
CREATE POLICY corpus_versions_loader_write ON corpus_versions FOR ALL TO cc_legal_loader USING (true) WITH CHECK (true);
CREATE POLICY corpus_documents_loader_write ON corpus_documents FOR ALL TO cc_legal_loader USING (true) WITH CHECK (true);
CREATE POLICY corpus_passages_loader_write ON corpus_passages FOR ALL TO cc_legal_loader USING (true) WITH CHECK (true);
CREATE POLICY rule_legal_refs_loader_write ON rule_legal_refs FOR ALL TO cc_legal_loader USING (true) WITH CHECK (true);
CREATE POLICY corpus_versions_owner_migrate ON corpus_versions FOR ALL TO cc_owner USING (true) WITH CHECK (true);
CREATE POLICY corpus_documents_owner_migrate ON corpus_documents FOR ALL TO cc_owner USING (true) WITH CHECK (true);
CREATE POLICY corpus_passages_owner_migrate ON corpus_passages FOR ALL TO cc_owner USING (true) WITH CHECK (true);
CREATE POLICY rule_legal_refs_owner_migrate ON rule_legal_refs FOR ALL TO cc_owner USING (true) WITH CHECK (true);

-- +goose Down

DROP TABLE rule_legal_refs;
DROP TABLE corpus_passages;
DROP TABLE corpus_documents;
DROP TABLE corpus_versions;
REVOKE USAGE ON SCHEMA public FROM cc_legal_loader;
DROP FUNCTION enforce_corpus_passage_draft_write();
DROP FUNCTION enforce_corpus_document_draft_write();
DROP FUNCTION enforce_corpus_version_lifecycle();
