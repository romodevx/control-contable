-- Security review M7-1 F2 (decided in M7-4.6): account deletion must not erase another
-- user's conflict or TRANSFER evidence (threat model C2: the runbook correlates repeat
-- attackers across conflicts).
--
-- purge_revenuecat_events_for_user(uuid, text) replaces the single-argument purge:
--   * a row naming only the deleted user is deleted, as before;
--   * a row that also names someone else (another user id in user_ids, or another
--     UUID-shaped or already pseudonymized id in app_user_id, original_app_user_id,
--     aliases, transferred_from, transferred_to) is kept until the 90-day purge, with
--     every spelling of the deleted user's id replaced by p_user_hash: the keyed user
--     hash the API writes in logs (userhash), so the runbook can still match it.
-- The caller computes the hash (the database never holds the pepper); it must be 32
-- lower-case hex characters. The C1 guard (the current user only) is unchanged.
-- The old single-argument function is dropped: it had no caller yet (deleteMe is wired
-- in this story), and keeping it would leave a path that deletes the evidence.

-- +goose Up

SET LOCAL lock_timeout = '5s';

CREATE POLICY revenuecat_events_purge_update ON revenuecat_events FOR UPDATE TO kt_worker_definer
  USING (true) WITH CHECK (true);
GRANT SELECT (event_id), UPDATE (app_user_id, user_ids, projection) ON revenuecat_events TO kt_worker_definer;

GRANT CREATE ON SCHEMA public TO kt_worker_definer;
SET LOCAL ROLE kt_worker_definer;
-- Dropping in the Up breaks expand/contract on purpose, and is safe only because
-- 0100 is unreleased: module_subscriptions has never shipped, so no deployed API
-- calls the one-argument purge. Once the module ships, a signature change must add
-- the new function first and drop the old one in a later contract migration.
DROP FUNCTION purge_revenuecat_events_for_user(uuid);
-- +goose StatementBegin
CREATE FUNCTION purge_revenuecat_events_for_user(p_user_id uuid, p_user_hash text) RETURNS integer
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  uid text := lower(p_user_id::text);
  uuid_shape constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
  hash_shape constant text := '^[0-9a-f]{32}$';
  list_key text;
  r record;
  ids text[];
  others boolean;
  proj jsonb;
  touched integer := 0;
BEGIN
  IF p_user_id IS DISTINCT FROM public.app_user_id() THEN
    RAISE EXCEPTION 'user-scoped purge may target only the current user' USING ERRCODE = '42501';
  END IF;
  IF p_user_hash IS NULL OR p_user_hash !~ hash_shape THEN
    RAISE EXCEPTION 'the user hash must be 32 lower-case hex characters' USING ERRCODE = '22023';
  END IF;
  FOR r IN
    SELECT e.event_id, e.app_user_id, e.user_ids, e.projection FROM public.revenuecat_events e
     WHERE p_user_id = ANY(e.user_ids)
        OR lower(e.app_user_id) = uid
        OR strpos(lower(e.projection::text), uid) > 0
       FOR UPDATE
  LOOP
    -- Every identity the row names, lower-cased (JSON null or non-list values skipped).
    ids := ARRAY[lower(r.app_user_id), lower(r.projection->>'original_app_user_id')];
    FOREACH list_key IN ARRAY ARRAY['aliases','transferred_from','transferred_to'] LOOP
      IF jsonb_typeof(r.projection->list_key) = 'array' THEN
        ids := ids || ARRAY(SELECT lower(v) FROM jsonb_array_elements_text(r.projection->list_key) AS a(v));
      END IF;
    END LOOP;
    IF NOT (uid = ANY(ids) OR p_user_id = ANY(r.user_ids)) THEN
      CONTINUE; -- the text pre-filter matched an unrelated field
    END IF;
    others := EXISTS (SELECT 1 FROM unnest(r.user_ids) AS u(id) WHERE u.id <> p_user_id)
      OR EXISTS (SELECT 1 FROM unnest(ids) AS i(id) WHERE i.id <> uid AND (i.id ~ uuid_shape OR i.id ~ hash_shape));
    IF NOT others THEN
      DELETE FROM public.revenuecat_events WHERE event_id = r.event_id;
    ELSE
      proj := r.projection;
      IF lower(proj->>'app_user_id') = uid THEN
        proj := jsonb_set(proj, '{app_user_id}', to_jsonb(p_user_hash));
      END IF;
      IF lower(proj->>'original_app_user_id') = uid THEN
        proj := jsonb_set(proj, '{original_app_user_id}', to_jsonb(p_user_hash));
      END IF;
      FOREACH list_key IN ARRAY ARRAY['aliases','transferred_from','transferred_to'] LOOP
        IF jsonb_typeof(proj->list_key) = 'array' THEN
          proj := jsonb_set(proj, ARRAY[list_key], (
            SELECT COALESCE(jsonb_agg(CASE WHEN jsonb_typeof(a.j) = 'string' AND lower(a.j #>> '{}') = uid
                                           THEN to_jsonb(p_user_hash) ELSE a.j END ORDER BY a.n), '[]'::jsonb)
              FROM jsonb_array_elements(proj->list_key) WITH ORDINALITY AS a(j, n)
          ));
        END IF;
      END LOOP;
      UPDATE public.revenuecat_events
         SET user_ids = array_remove(r.user_ids, p_user_id),
             app_user_id = CASE WHEN lower(r.app_user_id) = uid THEN p_user_hash ELSE r.app_user_id END,
             projection = proj
       WHERE event_id = r.event_id;
    END IF;
    touched := touched + 1;
  END LOOP;
  RETURN touched;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION purge_revenuecat_events_for_user(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION purge_revenuecat_events_for_user(uuid, text) TO kt_app;
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM kt_worker_definer;

-- +goose Down

SET LOCAL lock_timeout = '5s';

GRANT CREATE ON SCHEMA public TO kt_worker_definer;
SET LOCAL ROLE kt_worker_definer;
DROP FUNCTION purge_revenuecat_events_for_user(uuid, text);
-- +goose StatementBegin
CREATE FUNCTION purge_revenuecat_events_for_user(p_user_id uuid) RETURNS integer
  LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE removed integer;
BEGIN
  IF p_user_id IS DISTINCT FROM public.app_user_id() THEN
    RAISE EXCEPTION 'user-scoped purge may target only the current user' USING ERRCODE='42501';
  END IF;
  DELETE FROM public.revenuecat_events e
  WHERE p_user_id = ANY(e.user_ids)
     OR e.app_user_id = p_user_id::text
     OR e.projection->>'original_app_user_id' = p_user_id::text
     OR COALESCE(e.projection->'aliases','[]'::jsonb) @> to_jsonb(ARRAY[p_user_id::text])
     OR COALESCE(e.projection->'transferred_from','[]'::jsonb) @> to_jsonb(ARRAY[p_user_id::text])
     OR COALESCE(e.projection->'transferred_to','[]'::jsonb) @> to_jsonb(ARRAY[p_user_id::text]);
  GET DIAGNOSTICS removed = ROW_COUNT;
  RETURN removed;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION purge_revenuecat_events_for_user(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION purge_revenuecat_events_for_user(uuid) TO kt_app;
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM kt_worker_definer;
REVOKE SELECT (event_id), UPDATE (app_user_id, user_ids, projection) ON revenuecat_events FROM kt_worker_definer;
DROP POLICY revenuecat_events_purge_update ON revenuecat_events;
