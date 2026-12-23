-- Security review M7-4 R3: cmd/comp needs to know which environment a database is,
-- from the database itself, never from the operator's APP_ENV (the Cloud SQL Auth
-- Proxy listens on loopback). A placeholder GUC set with ALTER DATABASE needs a
-- superuser, which Cloud SQL does not give, so the marker is this one-row table.
--
-- The migration reads nothing environment-specific: the row is written per
-- environment by kt_owner after the migrations (runbooks/subscriptions.md,
-- "Environment marker"). Only kt_owner writes it; only kt_comp_admin reads it.
-- No user data, but RLS is enabled and forced like every table.

-- +goose Up

SET LOCAL lock_timeout = '5s';

CREATE TABLE deployment_marker (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  environment text NOT NULL CHECK (environment IN ('local', 'dev', 'staging', 'production')),
  set_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE deployment_marker IS 'The environment this database serves (one row), set by kt_owner per environment; read by cmd/comp.';
ALTER TABLE deployment_marker ENABLE ROW LEVEL SECURITY;
ALTER TABLE deployment_marker FORCE ROW LEVEL SECURITY;
CREATE POLICY deployment_marker_owner_all ON deployment_marker FOR ALL TO kt_owner USING (true) WITH CHECK (true);
CREATE POLICY deployment_marker_comp_admin_read ON deployment_marker FOR SELECT TO kt_comp_admin USING (true);
REVOKE ALL ON deployment_marker FROM PUBLIC;
GRANT SELECT ON deployment_marker TO kt_comp_admin;

-- +goose Down

SET LOCAL lock_timeout = '5s';

DROP TABLE deployment_marker;
