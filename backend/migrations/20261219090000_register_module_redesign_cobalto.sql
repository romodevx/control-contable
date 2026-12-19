-- Register module_redesign_cobalto (RD-0.2): the Cobalto redesign's client flag, OFF, in no
-- preset. Sources: docs/project-specs/PLAN-redesign-cobalto.md §3 (delivery behind a client
-- flag) and §4 (RD-0.2).
--
-- The flag gates no API operation (no x-module in the contract): the app reads it from
-- GET /v1/flags to pick the Cobalto direction and shell. It joins demo_core once RD-10 passes;
-- demo_full keeps meaning "every product module", so a demo never shows the unfinished
-- redesign.

-- +goose Up
INSERT INTO feature_flags (key, description) VALUES
  ('module_redesign_cobalto', 'Cobalto redesign of the mobile app (client only)');

-- +goose Down
-- No preset holds the flag; any membership would go with it (ON DELETE CASCADE).
DELETE FROM feature_flags WHERE key = 'module_redesign_cobalto';
