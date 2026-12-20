-- Code review M7-4 m3 / security review I4: the account-deletion purge found its
-- candidate rows with strpos(lower(projection::text), uid), a sequential scan of the
-- whole 90-day inbox inside deleteMe's transaction.
--
-- revenuecat_event_identities(app_user_id, projection) is every identity a row names,
-- lower-cased: app_user_id and the D4 projection's original_app_user_id, aliases,
-- transferred_from and transferred_to (the fields the purge rewrites). A GIN index on
-- it plus the existing user_ids GIN index (now queried with @>, which GIN serves;
-- = ANY() it does not) serve the candidate scan as a BitmapOr:
-- O(log n + k) for k matching rows instead of O(n) over the inbox. The purge's own
-- per-row check is unchanged.
--
-- CREATE INDEX (not CONCURRENTLY) inside the migration's transaction: the inbox is
-- bounded by the 90-day purge and only the webhook writes it, which retries.

-- +goose Up

SET LOCAL lock_timeout = '5s';

-- +goose StatementBegin
CREATE FUNCTION revenuecat_event_identities(p_app_user_id text, p_projection jsonb) RETURNS text[]
  LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = pg_catalog
AS $$
  SELECT array_remove(
    ARRAY[lower(p_app_user_id), lower(p_projection->>'original_app_user_id')]
    || ARRAY(
      SELECT lower(v)
        FROM unnest(ARRAY['aliases', 'transferred_from', 'transferred_to']) AS k(key)
       CROSS JOIN LATERAL jsonb_array_elements_text(
         CASE WHEN jsonb_typeof(p_projection->k.key) = 'array' THEN p_projection->k.key ELSE '[]'::jsonb END
       ) AS a(v)
    ),
    NULL)
$$;
-- +goose StatementEnd
COMMENT ON FUNCTION revenuecat_event_identities(text, jsonb) IS
  'Every identity an inbox row names, lower-cased; indexed for the account-deletion purge.';
REVOKE ALL ON FUNCTION revenuecat_event_identities(text, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION revenuecat_event_identities(text, jsonb) TO cc_worker_definer, cc_webhook, cc_worker;

CREATE INDEX revenuecat_events_identities_idx ON revenuecat_events
  USING gin (revenuecat_event_identities(app_user_id, projection));

GRANT CREATE ON SCHEMA public TO cc_worker_definer;
SET LOCAL ROLE cc_worker_definer;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION purge_revenuecat_events_for_user(p_user_id uuid, p_user_hash text) RETURNS integer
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
     WHERE e.user_ids @> ARRAY[p_user_id]
        OR public.revenuecat_event_identities(e.app_user_id, e.projection) @> ARRAY[uid]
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
      CONTINUE; -- defensive: the candidate index and this check read the same fields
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
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM cc_worker_definer;

-- +goose Down

SET LOCAL lock_timeout = '5s';

GRANT CREATE ON SCHEMA public TO cc_worker_definer;
SET LOCAL ROLE cc_worker_definer;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION purge_revenuecat_events_for_user(p_user_id uuid, p_user_hash text) RETURNS integer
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
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM cc_worker_definer;

DROP INDEX revenuecat_events_identities_idx;
DROP FUNCTION revenuecat_event_identities(text, jsonb);
