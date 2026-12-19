-- +goose Up
INSERT INTO feature_flags (key, description)
VALUES
  ('module_activity', 'LG SAT economic activity catalog and taxpayer selection'),
  ('module_legalgrounding', 'LG legal citations and activity link');

-- +goose Down
DELETE FROM feature_flags WHERE key IN ('module_activity', 'module_legalgrounding');
