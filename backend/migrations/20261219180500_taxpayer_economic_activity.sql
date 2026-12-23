-- LG-2.2: optional, confirmed activity on a taxpayer; additive only.
-- +goose Up

SET LOCAL lock_timeout = '5s';

ALTER TABLE taxpayers
  ADD COLUMN economic_activity_catalog_version uuid,
  ADD COLUMN economic_activity_code text,
  ADD COLUMN economic_activity_label text,
  ADD COLUMN economic_activity_source text,
  ADD COLUMN economic_activity_confirmed_at timestamptz,
  ADD CONSTRAINT taxpayers_economic_activity_catalog_fk
    FOREIGN KEY (economic_activity_catalog_version, economic_activity_code)
    REFERENCES economic_activities (catalog_version, code) ON DELETE RESTRICT,
  ADD CONSTRAINT taxpayers_economic_activity_label_length
    CHECK (economic_activity_label IS NULL OR char_length(economic_activity_label) BETWEEN 1 AND 80),
  ADD CONSTRAINT taxpayers_economic_activity_source_valid
    CHECK (economic_activity_source IS NULL OR economic_activity_source IN ('manual', 'ai', 'csf')),
  ADD CONSTRAINT taxpayers_economic_activity_all_or_none CHECK (
    (economic_activity_catalog_version IS NULL AND economic_activity_code IS NULL
      AND economic_activity_label IS NULL AND economic_activity_source IS NULL
      AND economic_activity_confirmed_at IS NULL)
    OR
    (economic_activity_catalog_version IS NOT NULL AND economic_activity_code IS NOT NULL
      AND economic_activity_label IS NOT NULL AND economic_activity_source IS NOT NULL
      AND economic_activity_confirmed_at IS NOT NULL)
  );

GRANT INSERT (economic_activity_catalog_version, economic_activity_code, economic_activity_label,
              economic_activity_source, economic_activity_confirmed_at) ON taxpayers TO kt_app;
GRANT UPDATE (economic_activity_catalog_version, economic_activity_code, economic_activity_label,
              economic_activity_source, economic_activity_confirmed_at) ON taxpayers TO kt_app;

-- +goose Down
REVOKE INSERT (economic_activity_catalog_version, economic_activity_code, economic_activity_label,
               economic_activity_source, economic_activity_confirmed_at) ON taxpayers FROM kt_app;
REVOKE UPDATE (economic_activity_catalog_version, economic_activity_code, economic_activity_label,
               economic_activity_source, economic_activity_confirmed_at) ON taxpayers FROM kt_app;
ALTER TABLE taxpayers
  DROP CONSTRAINT taxpayers_economic_activity_all_or_none,
  DROP CONSTRAINT taxpayers_economic_activity_source_valid,
  DROP CONSTRAINT taxpayers_economic_activity_label_length,
  DROP CONSTRAINT taxpayers_economic_activity_catalog_fk,
  DROP COLUMN economic_activity_confirmed_at,
  DROP COLUMN economic_activity_source,
  DROP COLUMN economic_activity_label,
  DROP COLUMN economic_activity_code,
  DROP COLUMN economic_activity_catalog_version;
