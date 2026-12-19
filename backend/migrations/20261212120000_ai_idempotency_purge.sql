-- Purge AI request idempotency digests after their 24-hour replay window.
-- The worker calls a SECURITY DEFINER function owned by cc_worker_definer; the role's
-- RLS policies and column grants permit deleting only expired rows across all users.

-- +goose Up

SET LOCAL lock_timeout = '5s';

-- +goose StatementBegin
CREATE FUNCTION purge_ai_idempotency_cutoff() RETURNS timestamptz
  LANGUAGE sql STABLE PARALLEL SAFE
  SET search_path = pg_catalog, pg_temp
AS $$ SELECT now() - interval '24 hours' $$;
-- +goose StatementEnd
COMMENT ON FUNCTION purge_ai_idempotency_cutoff() IS
  'AI request idempotency keys older than the 24-hour replay window are purged.';
REVOKE ALL ON FUNCTION purge_ai_idempotency_cutoff() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION purge_ai_idempotency_cutoff() TO cc_worker_definer;

CREATE POLICY ai_idempotency_keys_purge_select ON ai_idempotency_keys FOR SELECT TO cc_worker_definer
  USING (created_at < (SELECT purge_ai_idempotency_cutoff()));
CREATE POLICY ai_idempotency_keys_purge_delete ON ai_idempotency_keys FOR DELETE TO cc_worker_definer
  USING (created_at < (SELECT purge_ai_idempotency_cutoff()));
GRANT SELECT (user_id, kind, key_hash, created_at), DELETE ON ai_idempotency_keys TO cc_worker_definer;

-- +goose StatementBegin
CREATE FUNCTION purge_ai_idempotency_keys(p_batch_size integer) RETURNS integer
  LANGUAGE plpgsql VOLATILE
  SECURITY DEFINER
  SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  max_batch_size CONSTANT integer := 5000;
  cutoff CONSTANT timestamptz := public.purge_ai_idempotency_cutoff();
  purged integer;
BEGIN
  IF p_batch_size IS NULL OR p_batch_size < 1 OR p_batch_size > max_batch_size THEN
    RAISE EXCEPTION 'batch size must be between 1 and %', max_batch_size
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  DELETE FROM public.ai_idempotency_keys AS r
  WHERE (r.user_id, r.kind, r.key_hash) IN (
    SELECT d.user_id, d.kind, d.key_hash
    FROM public.ai_idempotency_keys AS d
    WHERE d.created_at < cutoff
    ORDER BY d.created_at
    LIMIT p_batch_size
  )
    AND r.created_at < cutoff;
  GET DIAGNOSTICS purged = ROW_COUNT;
  RETURN purged;
END
$$;
-- +goose StatementEnd
COMMENT ON FUNCTION purge_ai_idempotency_keys(integer) IS
  'Deletes up to p_batch_size AI idempotency keys older than 24 hours across users; executable by cc_worker.';

REVOKE ALL ON FUNCTION purge_ai_idempotency_keys(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION purge_ai_idempotency_keys(integer) TO cc_worker;
GRANT CREATE ON SCHEMA public TO cc_worker_definer;
ALTER FUNCTION purge_ai_idempotency_keys(integer) OWNER TO cc_worker_definer;
REVOKE CREATE ON SCHEMA public FROM cc_worker_definer;

-- +goose Down

SET LOCAL ROLE cc_worker_definer;
DROP FUNCTION purge_ai_idempotency_keys(integer);
RESET ROLE;

REVOKE DELETE ON ai_idempotency_keys FROM cc_worker_definer;
REVOKE SELECT (user_id, kind, key_hash, created_at) ON ai_idempotency_keys FROM cc_worker_definer;
DROP POLICY ai_idempotency_keys_purge_delete ON ai_idempotency_keys;
DROP POLICY ai_idempotency_keys_purge_select ON ai_idempotency_keys;
DROP FUNCTION purge_ai_idempotency_cutoff();
