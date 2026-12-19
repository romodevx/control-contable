-- Put module_redesign_cobalto in demo_core (RD-11.3): RD-1..RD-10 are done, so the core demo
-- shows the Cobalto look. demo_monetization is demo_core + subscriptions, so it follows;
-- demo_full keeps meaning "every product module" and the redesign is a client look, not a
-- module. module_activity and the legal-grounding flags are not registered yet and stay out.
-- Sources: docs/project-specs/PLAN-redesign-cobalto.md §3 (mechanism, step 1) and §4 (RD-11.3).
-- Presets are applied by hand (make flags ARGS="apply-preset demo_core"); this changes no
-- flag's state.

-- +goose Up
INSERT INTO flag_preset_flags (preset_name, flag_key) VALUES
  ('demo_core', 'module_redesign_cobalto'),
  ('demo_monetization', 'module_redesign_cobalto');

UPDATE flag_presets
SET description = 'Core flow: auth, taxpayers, incomes, expenses, tax engine, dashboard + AI-assisted capture, Cobalto look'
WHERE name = 'demo_core';

-- +goose Down
DELETE FROM flag_preset_flags
WHERE flag_key = 'module_redesign_cobalto'
  AND preset_name IN ('demo_core', 'demo_monetization');

UPDATE flag_presets
SET description = 'Core flow: auth, taxpayers, incomes, expenses, tax engine, dashboard + AI-assisted capture'
WHERE name = 'demo_core';
