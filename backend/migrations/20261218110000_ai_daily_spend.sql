-- Global AI spend rollup. It stores only a calendar day and aggregate amount.

-- +goose Up
SET LOCAL lock_timeout = '5s';

CREATE TABLE ai_daily_spend (
  day            date        PRIMARY KEY,
  cost_micro_usd bigint      NOT NULL DEFAULT 0 CHECK (cost_micro_usd >= 0),
  updated_at     timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE ai_daily_spend IS
  'Global daily AI spend only; no user identifiers or personal data.';
-- RLS like every table, even though no row belongs to a user.
ALTER TABLE ai_daily_spend ENABLE ROW LEVEL SECURITY;
ALTER TABLE ai_daily_spend FORCE ROW LEVEL SECURITY;
-- Intent: the app reads the aggregate to enforce the global cap; it never writes it.
CREATE POLICY ai_daily_spend_select_app ON ai_daily_spend FOR SELECT TO kt_app USING (true);
-- Intent: only the owner-run rollup trigger writes the aggregate.
CREATE POLICY ai_daily_spend_rollup_owner ON ai_daily_spend FOR ALL TO kt_owner USING (true) WITH CHECK (true);
GRANT SELECT ON ai_daily_spend TO kt_app;

-- Spend remains recorded after it happens, even if the source ai_usage row is later
-- removed by account deletion. ai_usage is append-only to kt_app; this trigger accounts
-- only for new billed usage and deliberately does not reverse UPDATEs or DELETEs.
-- +goose StatementBegin
CREATE FUNCTION ai_usage_rollup_daily_spend()
RETURNS trigger
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
  INSERT INTO public.ai_daily_spend (day, cost_micro_usd)
  VALUES ((NEW.created_at AT TIME ZONE 'America/Mexico_City')::date, NEW.cost_micro_usd)
  ON CONFLICT (day) DO UPDATE
  SET cost_micro_usd = ai_daily_spend.cost_micro_usd + EXCLUDED.cost_micro_usd,
      updated_at = now();
  RETURN NEW;
END
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION ai_usage_rollup_daily_spend() FROM PUBLIC;

CREATE TRIGGER ai_usage_rollup_daily_spend
AFTER INSERT ON ai_usage
FOR EACH ROW
WHEN (NEW.cost_micro_usd > 0)
EXECUTE FUNCTION ai_usage_rollup_daily_spend();

-- +goose Down
DROP TRIGGER ai_usage_rollup_daily_spend ON ai_usage;
DROP FUNCTION ai_usage_rollup_daily_spend();
DROP TABLE ai_daily_spend;
