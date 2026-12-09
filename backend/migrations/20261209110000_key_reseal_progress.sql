-- FU2-3: a persisted scan hint prevents unreadable rows at the front from starving later ids.
-- +goose Up

CREATE TABLE key_reseal_progress (
  target text PRIMARY KEY,
  after_id text NOT NULL DEFAULT '',
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT key_reseal_progress_target_check CHECK (target IN (
    'users.email_encrypted', 'taxpayers.rfc_encrypted', 'devices.token_ciphertext'
  ))
);
ALTER TABLE key_reseal_progress OWNER TO cc_owner;
REVOKE ALL ON key_reseal_progress FROM PUBLIC, cc_app, cc_worker;
GRANT USAGE ON SCHEMA public TO cc_reseal_definer;
GRANT SELECT, INSERT, UPDATE ON key_reseal_progress TO cc_reseal_definer;
ALTER TABLE key_reseal_progress ENABLE ROW LEVEL SECURITY;
ALTER TABLE key_reseal_progress FORCE ROW LEVEL SECURITY;
-- The cursor rows hold user/taxpayer/device ids: only the re-seal definer functions reach them.
CREATE POLICY key_reseal_progress_definer ON key_reseal_progress
  FOR ALL TO cc_reseal_definer USING (true) WITH CHECK (true);

-- +goose StatementBegin
CREATE FUNCTION key_reseal_cursor(p_target text) RETURNS text
  LANGUAGE plpgsql STABLE SECURITY DEFINER
  SET search_path = pg_catalog, pg_temp
AS $$
DECLARE v_after text;
BEGIN
  IF p_target IS NULL OR p_target NOT IN ('users.email_encrypted', 'taxpayers.rfc_encrypted', 'devices.token_ciphertext') THEN
    RAISE EXCEPTION 'invalid key re-seal target';
  END IF;
  SELECT after_id INTO v_after FROM public.key_reseal_progress WHERE target = p_target;
  RETURN coalesce(v_after, '');
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION key_reseal_save_cursor(p_target text, p_after text) RETURNS void
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER
  SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF p_target IS NULL OR p_target NOT IN ('users.email_encrypted', 'taxpayers.rfc_encrypted', 'devices.token_ciphertext')
     OR p_after IS NULL OR length(p_after) > 64
     OR (p_after <> '' AND p_after !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') THEN
    RAISE EXCEPTION 'invalid key re-seal cursor';
  END IF;
  INSERT INTO public.key_reseal_progress(target, after_id, updated_at)
  VALUES (p_target, p_after, now())
  ON CONFLICT (target) DO UPDATE SET after_id = EXCLUDED.after_id, updated_at = EXCLUDED.updated_at;
END
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION key_reseal_cursor(text), key_reseal_save_cursor(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION key_reseal_cursor(text), key_reseal_save_cursor(text, text) TO cc_worker;
GRANT CREATE ON SCHEMA public TO cc_reseal_definer;
ALTER FUNCTION key_reseal_cursor(text) OWNER TO cc_reseal_definer;
ALTER FUNCTION key_reseal_save_cursor(text, text) OWNER TO cc_reseal_definer;
REVOKE CREATE ON SCHEMA public FROM cc_reseal_definer;

-- +goose Down
-- The functions belong to cc_reseal_definer; cc_owner (member WITH SET, NOINHERIT) drops them as it.
SET LOCAL ROLE cc_reseal_definer;
DROP FUNCTION key_reseal_cursor(text);
DROP FUNCTION key_reseal_save_cursor(text, text);
RESET ROLE;
DROP POLICY key_reseal_progress_definer ON key_reseal_progress;
REVOKE SELECT, INSERT, UPDATE ON key_reseal_progress FROM cc_reseal_definer;
REVOKE ALL ON key_reseal_progress FROM PUBLIC, cc_app, cc_worker;
DROP TABLE key_reseal_progress;
