-- Re-seal definer role (FU2-2, ADR-0012, docs/runbooks/key-rotation.md).
--
-- 1. Gate. 20261024100000_key_reseal.sql let cc_worker_definer see archived taxpayers
--    through taxpayers_key_reseal, gated on the GUC app.key_reseal_scan. Any session can
--    set that GUC, so a caller could widen every other cc_worker_definer function's view of
--    taxpayers; only their explicit filters kept that harmless. The re-seal's cross-user
--    reads now run as cc_reseal_definer, a NOLOGIN, NOINHERIT, NOBYPASSRLS role that no
--    runtime role is a member of: only its own SECURITY DEFINER functions run as it, so
--    its read-only policies are gated on the role (current_user) alone, USING (true).
--    The functions keep their names, signatures, results and EXECUTE grant (cc_worker),
--    so the running worker needs no change. They move by drop and re-create: cc_owner
--    cannot ALTER OWNER from one NOINHERIT role to another. The GUC, its function, its
--    policy and the column grants cc_worker_definer got only for the re-seal go away.
--
-- 2. updated_at. A re-seal rewrites a sealed column and its key id: the same plaintext,
--    another key. set_updated_at_unless_only(cols...) leaves updated_at alone when the
--    named columns changed and nothing else did (updated_at aside), and then keeps
--    OLD.updated_at even if the statement set it; otherwise it stamps now() (a real edit, an
--    email or RFC change with its hash, a no-op or updated_at-only UPDATE, as before). The
--    comparison is on the row as jsonb minus those columns: O(row width) per UPDATE.
--
-- Prerequisite (once per environment, as the bootstrap superuser): the role, as in
-- infra/local/postgres/bootstrap/roles.sql and docs/runbooks/key-rotation.md §0.
-- The drop and re-create commit atomically: a key_reseal call sees the old functions or the
-- new ones. Applying it between two runs avoids even a lock wait.

-- +goose Up

SET LOCAL lock_timeout = '5s';

-- +goose StatementBegin
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles
    WHERE rolname = 'cc_reseal_definer' AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
      AND NOT rolinherit AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication
  ) THEN
    RAISE EXCEPTION 'role cc_reseal_definer is missing or privileged'
      USING HINT = 'Create it as in infra/local/postgres/bootstrap/roles.sql (docs/runbooks/key-rotation.md §0).';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_auth_members
    WHERE roleid = 'cc_reseal_definer'::regrole AND member = 'cc_owner'::regrole
      AND set_option AND NOT inherit_option
  ) THEN
    RAISE EXCEPTION 'cc_owner must be a member of cc_reseal_definer WITH INHERIT FALSE, SET TRUE'
      USING HINT = 'See docs/runbooks/key-rotation.md §0.';
  END IF;
END
$$;
-- +goose StatementEnd

-- The old functions: only their owner drops them (cc_owner sets the role, inheriting nothing).
SET LOCAL ROLE cc_worker_definer;
DROP FUNCTION key_usage();
DROP FUNCTION reseal_pending_devices(smallint, uuid, integer);
DROP FUNCTION reseal_pending_taxpayers(smallint, uuid, integer);
DROP FUNCTION reseal_pending_users(smallint, uuid, integer);
RESET ROLE;

-- The GUC gate and what cc_worker_definer read only for the re-seal. Kept: users(id)
-- (withholding_backfill_users), devices(user_id) and taxpayers(user_id, archived_at)
-- (due_reminder_users).
DROP POLICY taxpayers_key_reseal ON taxpayers;
DROP FUNCTION key_reseal_scan();
REVOKE SELECT (id, rfc_key_id, rfc_hash_version) ON taxpayers FROM cc_worker_definer;
REVOKE SELECT (email_key_id, email_hash_version) ON users FROM cc_worker_definer;
REVOKE SELECT (id, token_key_id, token_hmac_version) ON devices FROM cc_worker_definer;

-- cc_reseal_definer: every row, ids and key/hash versions only.
GRANT USAGE ON SCHEMA public TO cc_reseal_definer;
CREATE POLICY users_key_reseal ON users FOR SELECT TO cc_reseal_definer USING (true);
CREATE POLICY taxpayers_key_reseal ON taxpayers FOR SELECT TO cc_reseal_definer USING (true);
CREATE POLICY devices_key_reseal ON devices FOR SELECT TO cc_reseal_definer USING (true);
GRANT SELECT (id, email_key_id, email_hash_version) ON users TO cc_reseal_definer;
GRANT SELECT (id, user_id, rfc_key_id, rfc_hash_version) ON taxpayers TO cc_reseal_definer;
GRANT SELECT (id, user_id, token_key_id, token_hmac_version) ON devices TO cc_reseal_definer;

-- +goose StatementBegin
CREATE FUNCTION reseal_pending_users(p_active_key_id smallint, p_after uuid, p_limit integer)
  RETURNS TABLE (id uuid, user_id uuid)
  LANGUAGE plpgsql STABLE
  SECURITY DEFINER
  SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF p_active_key_id IS NULL OR p_active_key_id < 1 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'an active key id >= 1 and a limit in [1, 1000] are required';
  END IF;
  RETURN QUERY
    SELECT u.id, u.id FROM public.users AS u
    WHERE u.email_key_id <> p_active_key_id AND (p_after IS NULL OR u.id > p_after)
    ORDER BY u.id LIMIT p_limit;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION reseal_pending_taxpayers(p_active_key_id smallint, p_after uuid, p_limit integer)
  RETURNS TABLE (id uuid, user_id uuid)
  LANGUAGE plpgsql STABLE
  SECURITY DEFINER
  SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF p_active_key_id IS NULL OR p_active_key_id < 1 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'an active key id >= 1 and a limit in [1, 1000] are required';
  END IF;
  RETURN QUERY
    SELECT t.id, t.user_id FROM public.taxpayers AS t
    WHERE t.rfc_key_id <> p_active_key_id AND (p_after IS NULL OR t.id > p_after)
    ORDER BY t.id LIMIT p_limit;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION reseal_pending_devices(p_active_key_id smallint, p_after uuid, p_limit integer)
  RETURNS TABLE (id uuid, user_id uuid)
  LANGUAGE plpgsql STABLE
  SECURITY DEFINER
  SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF p_active_key_id IS NULL OR p_active_key_id < 1 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'an active key id >= 1 and a limit in [1, 1000] are required';
  END IF;
  RETURN QUERY
    SELECT d.id, d.user_id FROM public.devices AS d
    WHERE d.token_key_id <> p_active_key_id AND (p_after IS NULL OR d.id > p_after)
    ORDER BY d.id LIMIT p_limit;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION key_usage()
  RETURNS TABLE (target text, version smallint, row_count bigint)
  LANGUAGE sql STABLE
  SECURITY DEFINER
  SET search_path = pg_catalog, pg_temp
AS $$
  SELECT x.target, x.version, x.row_count FROM (
    SELECT 'users.email_encrypted'::text AS target, u.email_key_id AS version, count(*) AS row_count
      FROM public.users AS u GROUP BY u.email_key_id
    UNION ALL
    SELECT 'users.email_hash', u.email_hash_version, count(*) FROM public.users AS u GROUP BY u.email_hash_version
    UNION ALL
    SELECT 'taxpayers.rfc_encrypted', t.rfc_key_id, count(*) FROM public.taxpayers AS t GROUP BY t.rfc_key_id
    UNION ALL
    SELECT 'taxpayers.rfc_hash', t.rfc_hash_version, count(*) FROM public.taxpayers AS t GROUP BY t.rfc_hash_version
    UNION ALL
    SELECT 'devices.token_ciphertext', d.token_key_id, count(*) FROM public.devices AS d GROUP BY d.token_key_id
    UNION ALL
    SELECT 'devices.token_hmac', d.token_hmac_version, count(*) FROM public.devices AS d GROUP BY d.token_hmac_version
  ) AS x
  ORDER BY x.target, x.version
$$;
-- +goose StatementEnd

COMMENT ON FUNCTION reseal_pending_users(smallint, uuid, integer) IS
  'ADR-0012: next page of users whose email is sealed with another key than the active one. Ids only. Definer: cc_reseal_definer.';
COMMENT ON FUNCTION reseal_pending_taxpayers(smallint, uuid, integer) IS
  'ADR-0012: next page of taxpayers (archived too) whose RFC is sealed with another key. Ids only. Definer: cc_reseal_definer.';
COMMENT ON FUNCTION reseal_pending_devices(smallint, uuid, integer) IS
  'ADR-0012: next page of devices whose push token is sealed with another key. Ids only. Definer: cc_reseal_definer.';
COMMENT ON FUNCTION key_usage() IS
  'ADR-0012: rows per key id of each sealed column and per pepper version of each blind index. Counts only. Definer: cc_reseal_definer.';

-- Grants first: once the definer owns them, cc_owner (not inheriting) may not grant on them.
REVOKE ALL ON FUNCTION reseal_pending_users(smallint, uuid, integer), reseal_pending_taxpayers(smallint, uuid, integer),
  reseal_pending_devices(smallint, uuid, integer), key_usage() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION reseal_pending_users(smallint, uuid, integer), reseal_pending_taxpayers(smallint, uuid, integer),
  reseal_pending_devices(smallint, uuid, integer), key_usage() TO cc_worker;
-- ALTER OWNER needs the new owner to hold CREATE on the schema: lent for these statements only.
GRANT CREATE ON SCHEMA public TO cc_reseal_definer;
ALTER FUNCTION reseal_pending_users(smallint, uuid, integer) OWNER TO cc_reseal_definer;
ALTER FUNCTION reseal_pending_taxpayers(smallint, uuid, integer) OWNER TO cc_reseal_definer;
ALTER FUNCTION reseal_pending_devices(smallint, uuid, integer) OWNER TO cc_reseal_definer;
ALTER FUNCTION key_usage() OWNER TO cc_reseal_definer;
REVOKE CREATE ON SCHEMA public FROM cc_reseal_definer;

-- updated_at: a change of the named columns alone keeps it. No EXECUTE grant: PostgreSQL
-- checks it when the trigger is created (as cc_owner), not when it fires.
-- +goose StatementBegin
CREATE FUNCTION set_updated_at_unless_only() RETURNS trigger
  LANGUAGE plpgsql
  SET search_path = pg_catalog
AS $$
DECLARE
  rest_new jsonb := to_jsonb(NEW) - TG_ARGV - 'updated_at';
  rest_old jsonb := to_jsonb(OLD) - TG_ARGV - 'updated_at';
BEGIN
  -- Representation-only change: the named columns differ, nothing else does. The caller's
  -- updated_at never survives: OLD's is kept here, now() is stamped below.
  IF rest_new = rest_old AND (to_jsonb(NEW) - 'updated_at') <> (to_jsonb(OLD) - 'updated_at') THEN
    NEW.updated_at := OLD.updated_at;
    RETURN NEW;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END
$$;
-- +goose StatementEnd
COMMENT ON FUNCTION set_updated_at_unless_only() IS
  'BEFORE UPDATE trigger: updated_at = transaction time, unless only the columns named as trigger arguments changed (a key re-seal, ADR-0012).';

CREATE OR REPLACE TRIGGER users_set_updated_at
  BEFORE UPDATE ON users
  FOR EACH ROW EXECUTE FUNCTION set_updated_at_unless_only('email_encrypted', 'email_key_id');
CREATE OR REPLACE TRIGGER taxpayers_set_updated_at
  BEFORE UPDATE ON taxpayers
  FOR EACH ROW EXECUTE FUNCTION set_updated_at_unless_only('rfc_encrypted', 'rfc_key_id');
CREATE OR REPLACE TRIGGER devices_set_updated_at
  BEFORE UPDATE ON devices
  FOR EACH ROW EXECUTE FUNCTION set_updated_at_unless_only('token_ciphertext', 'token_key_id');

-- +goose Down

SET LOCAL lock_timeout = '5s';

CREATE OR REPLACE TRIGGER devices_set_updated_at
  BEFORE UPDATE ON devices
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE OR REPLACE TRIGGER taxpayers_set_updated_at
  BEFORE UPDATE ON taxpayers
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE OR REPLACE TRIGGER users_set_updated_at
  BEFORE UPDATE ON users
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
DROP FUNCTION set_updated_at_unless_only();

SET LOCAL ROLE cc_reseal_definer;
DROP FUNCTION key_usage();
DROP FUNCTION reseal_pending_devices(smallint, uuid, integer);
DROP FUNCTION reseal_pending_taxpayers(smallint, uuid, integer);
DROP FUNCTION reseal_pending_users(smallint, uuid, integer);
RESET ROLE;

REVOKE SELECT (id, user_id, token_key_id, token_hmac_version) ON devices FROM cc_reseal_definer;
REVOKE SELECT (id, user_id, rfc_key_id, rfc_hash_version) ON taxpayers FROM cc_reseal_definer;
REVOKE SELECT (id, email_key_id, email_hash_version) ON users FROM cc_reseal_definer;
DROP POLICY devices_key_reseal ON devices;
DROP POLICY taxpayers_key_reseal ON taxpayers;
DROP POLICY users_key_reseal ON users;
REVOKE USAGE ON SCHEMA public FROM cc_reseal_definer;

-- Back to 20261024100000_key_reseal.sql exactly: the GUC gate under cc_worker_definer.
-- +goose StatementBegin
CREATE FUNCTION key_reseal_scan() RETURNS boolean
  LANGUAGE sql STABLE
  SET search_path = pg_catalog, pg_temp
AS $$ SELECT coalesce(current_setting('app.key_reseal_scan', true), '') = 'on' $$;
-- +goose StatementEnd
COMMENT ON FUNCTION key_reseal_scan() IS
  'True only inside a key re-seal function (ADR-0012). Policy key of taxpayers_key_reseal.';
REVOKE ALL ON FUNCTION key_reseal_scan() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION key_reseal_scan() TO cc_worker_definer;
CREATE POLICY taxpayers_key_reseal ON taxpayers FOR SELECT TO cc_worker_definer
  USING ((SELECT key_reseal_scan()));
GRANT SELECT (id, rfc_key_id, rfc_hash_version) ON taxpayers TO cc_worker_definer;
GRANT SELECT (email_key_id, email_hash_version) ON users TO cc_worker_definer;
GRANT SELECT (id, token_key_id, token_hmac_version) ON devices TO cc_worker_definer;

-- +goose StatementBegin
CREATE FUNCTION reseal_pending_users(p_active_key_id smallint, p_after uuid, p_limit integer)
  RETURNS TABLE (id uuid, user_id uuid)
  LANGUAGE plpgsql VOLATILE
  SECURITY DEFINER
  SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
  IF p_active_key_id IS NULL OR p_active_key_id < 1 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'an active key id >= 1 and a limit in [1, 1000] are required';
  END IF;
  RETURN QUERY
    SELECT u.id, u.id FROM public.users AS u
    WHERE u.email_key_id <> p_active_key_id AND (p_after IS NULL OR u.id > p_after)
    ORDER BY u.id LIMIT p_limit;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION reseal_pending_taxpayers(p_active_key_id smallint, p_after uuid, p_limit integer)
  RETURNS TABLE (id uuid, user_id uuid)
  LANGUAGE plpgsql VOLATILE
  SECURITY DEFINER
  SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
  IF p_active_key_id IS NULL OR p_active_key_id < 1 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'an active key id >= 1 and a limit in [1, 1000] are required';
  END IF;
  PERFORM set_config('app.key_reseal_scan', 'on', true);
  RETURN QUERY
    SELECT t.id, t.user_id FROM public.taxpayers AS t
    WHERE t.rfc_key_id <> p_active_key_id AND (p_after IS NULL OR t.id > p_after)
    ORDER BY t.id LIMIT p_limit;
  PERFORM set_config('app.key_reseal_scan', '', true);
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION reseal_pending_devices(p_active_key_id smallint, p_after uuid, p_limit integer)
  RETURNS TABLE (id uuid, user_id uuid)
  LANGUAGE plpgsql VOLATILE
  SECURITY DEFINER
  SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
  IF p_active_key_id IS NULL OR p_active_key_id < 1 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'an active key id >= 1 and a limit in [1, 1000] are required';
  END IF;
  RETURN QUERY
    SELECT d.id, d.user_id FROM public.devices AS d
    WHERE d.token_key_id <> p_active_key_id AND (p_after IS NULL OR d.id > p_after)
    ORDER BY d.id LIMIT p_limit;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION key_usage()
  RETURNS TABLE (target text, version smallint, row_count bigint)
  LANGUAGE plpgsql VOLATILE
  SECURITY DEFINER
  SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
  PERFORM set_config('app.key_reseal_scan', 'on', true);
  RETURN QUERY
    SELECT x.target, x.version, x.row_count FROM (
      SELECT 'users.email_encrypted'::text AS target, u.email_key_id AS version, count(*) AS row_count
        FROM public.users AS u GROUP BY u.email_key_id
      UNION ALL
      SELECT 'users.email_hash', u.email_hash_version, count(*) FROM public.users AS u GROUP BY u.email_hash_version
      UNION ALL
      SELECT 'taxpayers.rfc_encrypted', t.rfc_key_id, count(*) FROM public.taxpayers AS t GROUP BY t.rfc_key_id
      UNION ALL
      SELECT 'taxpayers.rfc_hash', t.rfc_hash_version, count(*) FROM public.taxpayers AS t GROUP BY t.rfc_hash_version
      UNION ALL
      SELECT 'devices.token_ciphertext', d.token_key_id, count(*) FROM public.devices AS d GROUP BY d.token_key_id
      UNION ALL
      SELECT 'devices.token_hmac', d.token_hmac_version, count(*) FROM public.devices AS d GROUP BY d.token_hmac_version
    ) AS x
    ORDER BY x.target, x.version;
  PERFORM set_config('app.key_reseal_scan', '', true);
END
$$;
-- +goose StatementEnd

COMMENT ON FUNCTION reseal_pending_users(smallint, uuid, integer) IS
  'ADR-0012: next page of users whose email is sealed with another key than the active one. Ids only.';
COMMENT ON FUNCTION reseal_pending_taxpayers(smallint, uuid, integer) IS
  'ADR-0012: next page of taxpayers (archived too) whose RFC is sealed with another key. Ids only.';
COMMENT ON FUNCTION reseal_pending_devices(smallint, uuid, integer) IS
  'ADR-0012: next page of devices whose push token is sealed with another key. Ids only.';
COMMENT ON FUNCTION key_usage() IS
  'ADR-0012: rows per key id of each sealed column and per pepper version of each blind index. Counts only.';

REVOKE ALL ON FUNCTION reseal_pending_users(smallint, uuid, integer), reseal_pending_taxpayers(smallint, uuid, integer),
  reseal_pending_devices(smallint, uuid, integer), key_usage() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION reseal_pending_users(smallint, uuid, integer), reseal_pending_taxpayers(smallint, uuid, integer),
  reseal_pending_devices(smallint, uuid, integer), key_usage() TO cc_worker;
GRANT CREATE ON SCHEMA public TO cc_worker_definer;
ALTER FUNCTION reseal_pending_users(smallint, uuid, integer) OWNER TO cc_worker_definer;
ALTER FUNCTION reseal_pending_taxpayers(smallint, uuid, integer) OWNER TO cc_worker_definer;
ALTER FUNCTION reseal_pending_devices(smallint, uuid, integer) OWNER TO cc_worker_definer;
ALTER FUNCTION key_usage() OWNER TO cc_worker_definer;
REVOKE CREATE ON SCHEMA public FROM cc_worker_definer;
