-- LG-2.1: versioned public RMF Anexo 6 catalog; no real source data is seeded here.
-- +goose Up

SET LOCAL lock_timeout = '5s';

CREATE TABLE economic_activity_catalogs (
  id uuid PRIMARY KEY DEFAULT uuidv7(),
  version text NOT NULL UNIQUE,
  source_description text NOT NULL,
  official_url text NOT NULL,
  source_sha256 text NOT NULL,
  retrieved_at date NOT NULL,
  status text NOT NULL DEFAULT 'draft',
  content_digest text,
  approved_at timestamptz,
  approved_by text,
  approval_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT economic_activity_catalogs_version_format CHECK (version ~ '^[0-9]{4}\.[0-9]+$'),
  CONSTRAINT economic_activity_catalogs_source_sha256 CHECK (source_sha256 ~ '^[0-9a-f]{64}$'),
  CONSTRAINT economic_activity_catalogs_url_https CHECK (official_url ~ '^https://[^[:space:]]+$'),
  CONSTRAINT economic_activity_catalogs_status_valid CHECK (status IN ('draft','approved','active','retired')),
  CONSTRAINT economic_activity_catalogs_digest_format CHECK (content_digest IS NULL OR content_digest ~ '^[0-9a-f]{64}$'),
  CONSTRAINT economic_activity_catalogs_approval_required CHECK (
    (status = 'draft' AND approved_at IS NULL AND approved_by IS NULL) OR
    (status <> 'draft' AND approved_at IS NOT NULL AND approved_by IS NOT NULL AND btrim(approved_by) <> '')
  )
);
CREATE UNIQUE INDEX economic_activity_catalogs_one_active ON economic_activity_catalogs ((status)) WHERE status = 'active';
CREATE TRIGGER economic_activity_catalogs_set_updated_at BEFORE UPDATE ON economic_activity_catalogs
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Permitted transitions are draft -> approved -> active -> retired, or approved -> retired.
-- Approval evidence and the content digest are write-once.
-- +goose StatementBegin
CREATE FUNCTION enforce_economic_activity_catalog_lifecycle() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'draft' OR NEW.approved_at IS NOT NULL OR NEW.approved_by IS NOT NULL OR NEW.approval_note IS NOT NULL OR NEW.content_digest IS NOT NULL THEN
      RAISE EXCEPTION 'activity catalogs must be created as unapproved drafts';
    END IF;
    RETURN NEW;
  END IF;
  IF TG_OP = 'DELETE' THEN
    IF OLD.status <> 'draft' THEN RAISE EXCEPTION 'only a draft activity catalog may be deleted'; END IF;
    RETURN OLD;
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.version IS DISTINCT FROM OLD.version OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR NEW.source_description IS DISTINCT FROM OLD.source_description OR NEW.official_url IS DISTINCT FROM OLD.official_url
     OR NEW.source_sha256 IS DISTINCT FROM OLD.source_sha256 OR NEW.retrieved_at IS DISTINCT FROM OLD.retrieved_at THEN
    RAISE EXCEPTION 'activity catalog identity and creation metadata are immutable';
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
    (OLD.status = 'draft' AND NEW.status = 'approved') OR
    (OLD.status = 'approved' AND NEW.status = 'active') OR
    (OLD.status = 'approved' AND NEW.status = 'retired') OR
    (OLD.status = 'active' AND NEW.status = 'retired')
  ) THEN RAISE EXCEPTION 'invalid activity catalog status transition: % -> %', OLD.status, NEW.status; END IF;
  IF NEW.status = 'approved' AND (NEW.content_digest IS NULL OR NEW.approved_at IS NULL OR NEW.approved_by IS NULL OR btrim(NEW.approved_by) = '') THEN
    RAISE EXCEPTION 'approval evidence and content digest are required';
  END IF;
  IF OLD.content_digest IS NOT NULL AND NEW.content_digest IS DISTINCT FROM OLD.content_digest THEN RAISE EXCEPTION 'content digest is immutable once set'; END IF;
  IF OLD.approved_at IS NOT NULL AND NEW.approved_at IS DISTINCT FROM OLD.approved_at THEN RAISE EXCEPTION 'approval evidence is immutable'; END IF;
  IF OLD.approved_by IS NOT NULL AND NEW.approved_by IS DISTINCT FROM OLD.approved_by THEN RAISE EXCEPTION 'approval evidence is immutable'; END IF;
  IF NEW.approval_note IS DISTINCT FROM OLD.approval_note AND NOT (OLD.status = 'draft' AND NEW.status = 'approved' AND OLD.approval_note IS NULL) THEN RAISE EXCEPTION 'approval evidence is immutable'; END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER economic_activity_catalogs_lifecycle BEFORE INSERT OR UPDATE OR DELETE ON economic_activity_catalogs
  FOR EACH ROW EXECUTE FUNCTION enforce_economic_activity_catalog_lifecycle();

-- One SQL counterpart to kernel/textnorm.NormalizeText for the generated vector.
-- +goose StatementBegin
CREATE FUNCTION activity_catalog_normalize(input text) RETURNS text LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT btrim(regexp_replace(
    regexp_replace(normalize(lower(input), NFD), U&'[\0300-\036f]', '', 'g'),
    '[[:space:]]+', ' ', 'g'))
$$;
-- +goose StatementEnd

CREATE TABLE economic_activities (
  catalog_version uuid NOT NULL REFERENCES economic_activity_catalogs(id) ON DELETE RESTRICT,
  code text NOT NULL,
  group_name text NOT NULL,
  subgroup_name text NOT NULL,
  description text NOT NULL,
  includes text NOT NULL DEFAULT '',
  tsv tsvector GENERATED ALWAYS AS (to_tsvector('spanish'::regconfig, activity_catalog_normalize(description || ' ' || includes))) STORED,
  PRIMARY KEY (catalog_version, code),
  CONSTRAINT economic_activities_code_format CHECK (code ~ '^[0-9]{6,8}$'),
  CONSTRAINT economic_activities_text_present CHECK (btrim(group_name) <> '' AND btrim(subgroup_name) <> '' AND btrim(description) <> '')
);
CREATE INDEX economic_activities_tsv_gin ON economic_activities USING gin (tsv);

CREATE TABLE activity_category_hints (
  catalog_version uuid NOT NULL REFERENCES economic_activity_catalogs(id) ON DELETE RESTRICT,
  group_name text NOT NULL,
  category_code text NOT NULL REFERENCES expense_categories(code) ON DELETE RESTRICT,
  confidence numeric(4,3) NOT NULL,
  reviewed boolean NOT NULL DEFAULT false,
  PRIMARY KEY (catalog_version, group_name, category_code),
  CONSTRAINT activity_category_hints_confidence CHECK (confidence >= 0 AND confidence <= 1),
  CONSTRAINT activity_category_hints_group_present CHECK (btrim(group_name) <> '')
);

-- Draft-only writes apply to every writer; app policies on child tables stay constant so
-- PostgreSQL can use the GIN index before the active-version join filters rows.
-- +goose StatementBegin
CREATE FUNCTION enforce_activity_catalog_draft_write() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE version_id uuid; version_status text;
BEGIN
  version_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.catalog_version ELSE NEW.catalog_version END;
  SELECT status INTO version_status FROM economic_activity_catalogs WHERE id = version_id FOR UPDATE;
  IF version_status IS DISTINCT FROM 'draft' THEN RAISE EXCEPTION 'activity rows may only be written while catalog is draft'; END IF;
  IF TG_OP = 'UPDATE' AND OLD.catalog_version IS DISTINCT FROM NEW.catalog_version THEN
    SELECT status INTO version_status FROM economic_activity_catalogs WHERE id = OLD.catalog_version FOR UPDATE;
    IF version_status IS DISTINCT FROM 'draft' THEN RAISE EXCEPTION 'activity rows may only be written while catalog is draft'; END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER economic_activities_draft_write BEFORE INSERT OR UPDATE OR DELETE ON economic_activities
  FOR EACH ROW EXECUTE FUNCTION enforce_activity_catalog_draft_write();
CREATE TRIGGER activity_category_hints_draft_write BEFORE INSERT OR UPDATE OR DELETE ON activity_category_hints
  FOR EACH ROW EXECUTE FUNCTION enforce_activity_catalog_draft_write();

ALTER TABLE economic_activity_catalogs ENABLE ROW LEVEL SECURITY;
ALTER TABLE economic_activity_catalogs FORCE ROW LEVEL SECURITY;
ALTER TABLE economic_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE economic_activities FORCE ROW LEVEL SECURITY;
ALTER TABLE activity_category_hints ENABLE ROW LEVEL SECURITY;
ALTER TABLE activity_category_hints FORCE ROW LEVEL SECURITY;
CREATE POLICY economic_activity_catalogs_owner ON economic_activity_catalogs TO cc_owner USING (true) WITH CHECK (true);
CREATE POLICY economic_activities_owner ON economic_activities TO cc_owner USING (true) WITH CHECK (true);
CREATE POLICY activity_category_hints_owner ON activity_category_hints TO cc_owner USING (true) WITH CHECK (true);
CREATE POLICY economic_activity_catalogs_app_read ON economic_activity_catalogs FOR SELECT TO cc_app USING (status = 'active');
-- Constant child-table policy leaves the GIN index usable; search joins the active catalog.
CREATE POLICY economic_activities_app_read ON economic_activities FOR SELECT TO cc_app USING (true);
CREATE POLICY activity_category_hints_app_read ON activity_category_hints FOR SELECT TO cc_app
  USING (EXISTS (SELECT 1 FROM economic_activity_catalogs c WHERE c.id=catalog_version AND c.status='active'));
CREATE POLICY economic_activity_catalogs_loader_write ON economic_activity_catalogs TO cc_legal_loader USING (true) WITH CHECK (true);
CREATE POLICY economic_activities_loader_write ON economic_activities TO cc_legal_loader USING (true) WITH CHECK (true);
CREATE POLICY activity_category_hints_loader_write ON activity_category_hints TO cc_legal_loader USING (true) WITH CHECK (true);
GRANT SELECT ON economic_activity_catalogs, economic_activities, activity_category_hints TO cc_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON economic_activity_catalogs TO cc_owner;
GRANT SELECT, INSERT, UPDATE, DELETE ON economic_activities, activity_category_hints TO cc_owner;
GRANT USAGE ON SCHEMA public TO cc_legal_loader;
GRANT SELECT, INSERT ON economic_activity_catalogs, economic_activities, activity_category_hints TO cc_legal_loader;
GRANT UPDATE (updated_at, content_digest) ON economic_activity_catalogs TO cc_legal_loader;
REVOKE ALL ON economic_activity_catalogs, economic_activities, activity_category_hints FROM PUBLIC, cc_worker, cc_webhook;
-- The generated tsvector and the search query call the normalizer as the writing or reading role.
REVOKE ALL ON FUNCTION activity_catalog_normalize(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION activity_catalog_normalize(text) TO cc_legal_loader, cc_app;

-- +goose Down
DROP TABLE activity_category_hints;
DROP TABLE economic_activities;
DROP TABLE economic_activity_catalogs;
DROP FUNCTION enforce_activity_catalog_draft_write();
DROP FUNCTION enforce_economic_activity_catalog_lifecycle();
DROP FUNCTION activity_catalog_normalize(text);
