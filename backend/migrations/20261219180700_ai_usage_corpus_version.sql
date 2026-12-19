-- LG-3.3: persist the selected legal corpus version with AI usage metadata.
-- This stores only an immutable version stamp; passages and model output stay transient.

-- +goose Up
ALTER TABLE ai_usage
  ADD COLUMN corpus_version text,
  ADD CONSTRAINT ai_usage_corpus_version_length CHECK (corpus_version IS NULL OR char_length(corpus_version) <= 32);

-- +goose Down
ALTER TABLE ai_usage DROP CONSTRAINT ai_usage_corpus_version_length;
ALTER TABLE ai_usage DROP COLUMN corpus_version;
