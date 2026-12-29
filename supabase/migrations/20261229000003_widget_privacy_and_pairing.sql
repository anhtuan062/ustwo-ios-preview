-- Widget settings stay separate from Map and notification settings.
ALTER TABLE public.sharing_settings
  ADD COLUMN widget_caption boolean NOT NULL DEFAULT true,
  ADD COLUMN widget_location boolean NOT NULL DEFAULT true,
  ADD COLUMN widget_distance boolean NOT NULL DEFAULT true;
ALTER TABLE public.companion_pairings
  ADD COLUMN approved_pair_version integer,
  ADD COLUMN approved_allow_extras boolean NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS public.widget_rate_limits (
  bucket text PRIMARY KEY,
  window_start timestamptz NOT NULL,
  attempts integer NOT NULL
);
ALTER TABLE public.widget_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.widget_rate_limits FROM PUBLIC, anon, authenticated;
CREATE INDEX widget_rate_limits_window ON public.widget_rate_limits(window_start);

CREATE OR REPLACE FUNCTION public.widget_rate_allowed(p_bucket text, p_seconds integer, p_limit integer)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  INSERT INTO public.widget_rate_limits AS r (bucket, window_start, attempts)
  VALUES (p_bucket, now(), 1)
  ON CONFLICT (bucket) DO UPDATE SET
    attempts = CASE WHEN r.window_start + make_interval(secs => p_seconds) <= now() THEN 1
                    ELSE least(r.attempts + 1, p_limit + 1) END,
    window_start = CASE WHEN r.window_start + make_interval(secs => p_seconds) <= now() THEN now()
                        ELSE r.window_start END
  RETURNING attempts <= p_limit;
$$;

CREATE OR REPLACE FUNCTION public.start_widget_pairing(p_bucket text, p_purpose text, p_code text, p_secret_hash text, p_device_label text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_pair public.companion_pairings%ROWTYPE;
BEGIN
  DELETE FROM public.widget_rate_limits WHERE window_start < now() - interval '1 day';
  IF NOT public.widget_rate_allowed('start:' || p_bucket, 300, 12)
     OR NOT public.widget_rate_allowed('start:global', 300, 500) THEN
    RETURN jsonb_build_object('error', 'RATE_LIMITED');
  END IF;
  INSERT INTO public.companion_pairings(purpose, short_code, secret_hash, device_label)
  VALUES (p_purpose, p_code, p_secret_hash, p_device_label)
  ON CONFLICT (short_code) DO NOTHING RETURNING * INTO v_pair;
  IF NOT FOUND THEN RETURN jsonb_build_object('error', 'CODE_COLLISION'); END IF;
  RETURN jsonb_build_object('pairing_id', v_pair.id, 'short_code', v_pair.short_code, 'expires_at', v_pair.expires_at);
END;
$$;

-- Return business errors as data so attempt limits survive the transaction.
CREATE OR REPLACE FUNCTION public.approve_companion_pairing(p_short_code text, p_expected_purpose text, p_widget_extras boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_user uuid := auth.uid();
  v_couple uuid := public.active_couple_id();
  v_pair public.companion_pairings%ROWTYPE;
BEGIN
  IF v_user IS NULL OR NOT public.has_active_device_session(v_user) THEN
    RETURN jsonb_build_object('error', 'ACTIVE_DEVICE_SESSION_REQUIRED');
  END IF;
  IF v_couple IS NULL THEN RETURN jsonb_build_object('error', 'ACTIVE_COUPLE_REQUIRED'); END IF;
  IF p_expected_purpose IS NULL OR p_expected_purpose NOT IN ('widgetkit', 'scriptable', 'notify') THEN
    RETURN jsonb_build_object('error', 'PAIRING_PURPOSE_MISMATCH');
  END IF;
  IF NOT public.widget_rate_allowed('approve:' || v_user, 300, 12) THEN
    RETURN jsonb_build_object('error', 'RATE_LIMITED');
  END IF;
  SELECT * INTO v_pair FROM public.companion_pairings WHERE short_code = upper(btrim(p_short_code)) FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('error', 'PAIRING_CODE_NOT_FOUND'); END IF;
  IF v_pair.expires_at <= now() THEN RETURN jsonb_build_object('error', 'PAIRING_CODE_EXPIRED'); END IF;
  IF v_pair.attempt_count >= 5 THEN RETURN jsonb_build_object('error', 'PAIRING_CODE_LOCKED'); END IF;
  IF v_pair.status = 'revoked' THEN RETURN jsonb_build_object('error', 'PAIRING_CODE_CANCELLED'); END IF;
  IF v_pair.status <> 'pending' THEN RETURN jsonb_build_object('error', 'PAIRING_CODE_ALREADY_USED'); END IF;
  IF v_pair.purpose <> p_expected_purpose THEN
    UPDATE public.companion_pairings SET attempt_count = attempt_count + 1 WHERE id = v_pair.id;
    RETURN jsonb_build_object('error', 'PAIRING_PURPOSE_MISMATCH');
  END IF;
  UPDATE public.companion_pairings
  SET status = 'approved', user_id = v_user, couple_id = v_couple,
      device_session_id = public.current_device_session_id(), approved_at = now(),
      approved_pair_version = public.active_pair_version(v_couple),
      approved_allow_extras = coalesce(p_widget_extras, false) AND v_pair.purpose <> 'notify'
  WHERE id = v_pair.id;
  RETURN jsonb_build_object('pairing_id', v_pair.id, 'purpose', v_pair.purpose, 'device_label', v_pair.device_label, 'status', 'approved');
END;
$$;

-- Preserve the original RPC contract for earlier app versions and Notify.
CREATE OR REPLACE FUNCTION public.approve_companion_pairing(p_short_code text, p_expected_purpose text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_result jsonb;
BEGIN
  v_result := public.approve_companion_pairing(p_short_code, p_expected_purpose, false);
  IF v_result ? 'error' THEN
    PERFORM set_config('response.status', CASE WHEN v_result->>'error' = 'RATE_LIMITED' THEN '429' ELSE '400' END, true);
    RETURN v_result || jsonb_build_object('message', v_result->>'error');
  END IF;
  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.claim_widget_pairing(p_id uuid, p_secret_hash text, p_token_hash text, p_cancel boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_pair public.companion_pairings%ROWTYPE;
  v_grant public.widget_grants%ROWTYPE;
  v_version integer;
BEGIN
  SELECT * INTO v_pair FROM public.companion_pairings WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('error', 'PAIRING_NOT_FOUND'); END IF;
  IF v_pair.expires_at <= now() THEN RETURN jsonb_build_object('error', 'PAIRING_EXPIRED'); END IF;
  IF v_pair.attempt_count >= 5 THEN RETURN jsonb_build_object('error', 'PAIRING_CODE_LOCKED'); END IF;
  IF v_pair.secret_hash IS DISTINCT FROM p_secret_hash THEN
    UPDATE public.companion_pairings SET attempt_count = attempt_count + 1 WHERE id = p_id;
    RETURN jsonb_build_object('error', 'INVALID_SECRET');
  END IF;
  IF v_pair.status NOT IN ('pending', 'approved') THEN RETURN jsonb_build_object('error', 'PAIRING_NOT_CLAIMABLE'); END IF;
  IF p_cancel THEN
    UPDATE public.companion_pairings SET status = 'revoked' WHERE id = p_id;
    RETURN jsonb_build_object('status', 'cancelled');
  END IF;
  IF v_pair.status = 'pending' THEN RETURN jsonb_build_object('status', 'pending_approval'); END IF;

  SELECT pair_version INTO v_version FROM public.couples
  WHERE id = v_pair.couple_id AND status = 'active' FOR SHARE;
  IF v_version IS NULL OR v_version IS DISTINCT FROM v_pair.approved_pair_version OR NOT EXISTS (
    SELECT 1 FROM public.couple_members AS m JOIN public.couple_members AS p ON p.couple_id = m.couple_id AND p.user_id <> m.user_id
    WHERE m.couple_id = v_pair.couple_id AND m.user_id = v_pair.user_id
      AND m.confirmed_at IS NOT NULL AND m.rejected_at IS NULL AND p.confirmed_at IS NOT NULL AND p.rejected_at IS NULL
  ) THEN RETURN jsonb_build_object('error', 'COUPLE_NOT_ACTIVE'); END IF;
  PERFORM 1 FROM public.device_sessions WHERE id = v_pair.device_session_id AND user_id = v_pair.user_id
    AND is_active AND revoked_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RETURN jsonb_build_object('error', 'ACTIVE_DEVICE_SESSION_REQUIRED'); END IF;

  INSERT INTO public.widget_grants(user_id, couple_id, pair_version, device_session_id, companion_type, device_label, token_hash, allow_extras)
  VALUES (v_pair.user_id, v_pair.couple_id, v_version, v_pair.device_session_id, v_pair.purpose, v_pair.device_label,
          p_token_hash, v_pair.approved_allow_extras)
  RETURNING * INTO v_grant;
  UPDATE public.companion_pairings SET status = 'claimed', claimed_at = now() WHERE id = p_id;
  RETURN jsonb_build_object('grant_id', v_grant.id, 'companion_type', v_grant.companion_type, 'expires_at', v_grant.expires_at);
END;
$$;

CREATE OR REPLACE FUNCTION public.widget_visibility(p_couple_id uuid, p_photos boolean DEFAULT NULL, p_caption boolean DEFAULT NULL, p_location boolean DEFAULT NULL, p_distance boolean DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_user uuid := auth.uid(); v_settings public.sharing_settings%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS'; END IF;
  IF p_photos IS NOT NULL OR p_caption IS NOT NULL OR p_location IS NOT NULL OR p_distance IS NOT NULL THEN
    INSERT INTO public.sharing_settings(user_id, couple_id, allow_widget_photos, widget_caption, widget_location, widget_distance)
    VALUES (v_user, p_couple_id, coalesce(p_photos, true), coalesce(p_caption, true), coalesce(p_location, true), coalesce(p_distance, true))
    ON CONFLICT (user_id) DO UPDATE SET
      allow_widget_photos = coalesce(p_photos, sharing_settings.allow_widget_photos),
      widget_caption = coalesce(p_caption, sharing_settings.widget_caption),
      widget_location = coalesce(p_location, sharing_settings.widget_location),
      widget_distance = coalesce(p_distance, sharing_settings.widget_distance)
    RETURNING * INTO v_settings;
  ELSE
    SELECT * INTO v_settings FROM public.sharing_settings WHERE user_id = v_user;
  END IF;
  RETURN jsonb_build_object('photos', coalesce(v_settings.allow_widget_photos, true), 'caption', coalesce(v_settings.widget_caption, true),
    'location', coalesce(v_settings.widget_location, true), 'distance', coalesce(v_settings.widget_distance, true));
END;
$$;

-- The same relation drives latest, preview authorization, and the unseen count.
-- The Moments schema has no per-row expiry or delivery date; media.unlock_at gates delivery.
CREATE OR REPLACE FUNCTION public.eligible_widget_moments(p_couple uuid, p_version integer, p_viewer uuid, p_sender uuid, p_moment uuid DEFAULT NULL)
RETURNS TABLE(id uuid, caption text, created_at timestamptz, media_kind text, thumbnail_path text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT m.id, m.caption, m.created_at, a.media_kind,
    CASE WHEN a.thumbnail_path <> a.storage_path THEN a.thumbnail_path END
  FROM public.moments m JOIN public.media a ON a.id = m.media_id
    AND a.couple_id = m.couple_id AND a.pair_version = m.pair_version AND a.owner_id = m.sender_id
  WHERE m.couple_id = p_couple AND m.pair_version = p_version AND m.sender_id = p_sender
    AND (p_moment IS NULL OR m.id = p_moment)
    AND m.allow_widget AND m.recalled_at IS NULL AND m.created_at <= now()
    AND a.status = 'ready' AND NOT a.is_one_time AND (a.unlock_at IS NULL OR a.unlock_at <= now())
    AND a.media_kind IN ('photo', 'video', 'audio_photo', 'drawing', 'duo')
    AND NOT EXISTS (SELECT 1 FROM public.sharing_settings s WHERE s.user_id = p_viewer AND NOT s.allow_widget_photos);
$$;

CREATE OR REPLACE FUNCTION public.can_open_widget_moment(p_couple_id uuid, p_moment_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.widget_grants g WHERE g.user_id = auth.uid() AND g.couple_id = p_couple_id
      AND g.pair_version = public.active_pair_version(p_couple_id) AND g.device_session_id = public.current_device_session_id()
      AND g.companion_type IN ('widgetkit', 'scriptable') AND g.is_active AND g.revoked_at IS NULL AND g.expires_at > now()
  ) AND EXISTS (
    SELECT 1 FROM public.eligible_widget_moments(p_couple_id, public.active_pair_version(p_couple_id),
      auth.uid(), public.active_partner_id(p_couple_id), p_moment_id)
  );
$$;

CREATE OR REPLACE FUNCTION public.revoke_companion_grant(p_grant_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL OR NOT public.has_active_device_session(v_user) THEN RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED'; END IF;
  UPDATE public.widget_grants SET is_active = false, revoked_at = coalesce(revoked_at, now())
  WHERE id = p_grant_id AND user_id = v_user;
  IF NOT FOUND THEN RAISE EXCEPTION 'COMPANION_GRANT_NOT_FOUND'; END IF;
  UPDATE public.web_push_subscriptions SET is_active = false, revoked_at = coalesce(revoked_at, now()), updated_at = now()
  WHERE grant_id = p_grant_id AND user_id = v_user AND is_active;
  RETURN jsonb_build_object('grant_id', p_grant_id, 'revoked', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.widget_location_distance(p_lat double precision, p_lng double precision, q_lat double precision, q_lng double precision)
RETURNS double precision LANGUAGE sql IMMUTABLE STRICT SET search_path = public, pg_temp AS $$
  SELECT 2.0 * 6371008.8 * asin(least(1.0, sqrt(greatest(0.0,
    power(sin(radians(q_lat - p_lat) / 2.0), 2.0) + cos(radians(p_lat)) * cos(radians(q_lat))
    * power(sin(radians(q_lng - p_lng) / 2.0), 2.0)))));
$$;

CREATE OR REPLACE FUNCTION public.widget_current_fix(p_couple uuid, p_version integer, p_user uuid)
RETURNS TABLE(latitude double precision, longitude double precision, precision_level text, place_label text,
  measured_at timestamptz, expires_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT l.latitude, l.longitude, l.precision_level, l.place_label, l.measured_at,
    least(l.expires_at, CASE WHEN g.mode = 'live' THEN g.live_expires_at END)
  FROM public.location_grants g
  JOIN public.latest_locations l USING (user_id, couple_id, pair_version, grant_version)
  JOIN public.device_sessions d ON d.id = l.device_session_id AND d.user_id = l.user_id AND d.is_active AND d.revoked_at IS NULL
  WHERE g.user_id = p_user AND g.couple_id = p_couple AND g.pair_version = p_version
    AND g.mode <> 'private' AND g.revoked_at IS NULL
    AND (g.mode <> 'live' OR g.live_expires_at > now()) AND l.expires_at > now()
    AND l.measured_at <= now() + interval '60 seconds' AND l.accuracy_meters BETWEEN 0 AND 300
    AND l.latitude BETWEEN -90 AND 90 AND l.longitude BETWEEN -180 AND 180;
$$;

CREATE OR REPLACE FUNCTION public.read_widget_content(p_token_hash text, p_moment uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  g public.widget_grants%ROWTYPE;
  c public.couples%ROWTYPE;
  v_partner uuid;
  v_self public.sharing_settings%ROWTYPE;
  v_other public.sharing_settings%ROWTYPE;
  v_name text;
  v_latest record;
  v_fix record;
  v_own record;
  v_label text;
  v_fresh timestamptz;
  v_distance_until timestamptz;
  v_distance double precision;
  v_location_state text;
  v_zone text;
  v_today date;
  v_start date;
  v_until timestamptz;
  v_result jsonb;
BEGIN
  SELECT w.* INTO g FROM public.widget_grants w
  JOIN public.device_sessions d ON d.id = w.device_session_id AND d.user_id = w.user_id AND d.is_active AND d.revoked_at IS NULL
  JOIN public.couples a ON a.id = w.couple_id AND a.status = 'active' AND a.pair_version = w.pair_version
  JOIN public.couple_members m ON m.couple_id = a.id AND m.user_id = w.user_id AND m.confirmed_at IS NOT NULL AND m.rejected_at IS NULL
  WHERE w.token_hash = p_token_hash AND w.companion_type IN ('widgetkit', 'scriptable')
    AND w.is_active AND w.revoked_at IS NULL AND w.expires_at > now();
  IF NOT FOUND THEN RETURN jsonb_build_object('error', 'UNAUTHORIZED_OR_REVOKED'); END IF;
  SELECT user_id INTO v_partner FROM public.couple_members
  WHERE couple_id = g.couple_id AND user_id <> g.user_id AND confirmed_at IS NOT NULL AND rejected_at IS NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('error', 'UNAUTHORIZED_OR_REVOKED'); END IF;
  IF NOT public.widget_rate_allowed('read:' || g.id, 60, 30) THEN RETURN jsonb_build_object('error', 'RATE_LIMITED'); END IF;

  UPDATE public.widget_grants SET last_used_at = now() WHERE id = g.id AND (last_used_at IS NULL OR last_used_at < now() - interval '1 hour');
  IF p_moment IS NOT NULL THEN
    SELECT * INTO v_latest FROM public.eligible_widget_moments(g.couple_id, g.pair_version, g.user_id, v_partner, p_moment);
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'MOMENT_FORBIDDEN'); END IF;
    RETURN jsonb_build_object('storage_thumbnail_path', v_latest.thumbnail_path);
  END IF;

  SELECT * INTO c FROM public.couples WHERE id = g.couple_id;
  SELECT * INTO v_self FROM public.sharing_settings WHERE user_id = g.user_id;
  SELECT * INTO v_other FROM public.sharing_settings WHERE user_id = v_partner;
  SELECT display_name INTO v_name FROM public.profiles WHERE id = v_partner;
  WITH eligible AS MATERIALIZED (
    SELECT * FROM public.eligible_widget_moments(g.couple_id, g.pair_version, g.user_id, v_partner)
  )
  SELECT newest.*, (
    SELECT count(*) FROM eligible e WHERE e.id <> newest.id
    AND NOT EXISTS (SELECT 1 FROM public.moment_views mv WHERE mv.viewer_id = g.user_id
      AND mv.couple_id = g.couple_id AND mv.pair_version = g.pair_version AND mv.moment_id = e.id)
  ) AS other_unseen INTO v_latest
  FROM (SELECT * FROM eligible ORDER BY created_at DESC, id DESC LIMIT 1) newest;

  v_until := least(g.expires_at, now() + interval '30 minutes');
  v_result := jsonb_build_object('moment_id', v_latest.id, 'partner_name', v_name,
    'expires_at', v_until, 'grant_expires_at', g.expires_at);
  IF v_latest.id IS NOT NULL THEN
    v_result := v_result || jsonb_build_object('sender_name', v_name, 'media_kind', v_latest.media_kind,
      'created_at', v_latest.created_at, 'additional_unseen_count', v_latest.other_unseen,
      'deep_link', 'ustwo://moment/' || v_latest.id);
    IF v_latest.thumbnail_path IS NOT NULL THEN
      v_result := v_result || jsonb_build_object('thumbnail_path', '/thumb/' || v_latest.id);
    END IF;
    IF g.allow_caption AND coalesce(v_self.widget_caption, true) AND coalesce(v_other.widget_caption, true) THEN
      v_result := v_result || jsonb_strip_nulls(jsonb_build_object('caption', nullif(btrim(regexp_replace(btrim(v_latest.caption), '^\[style:[^]]*\]', '')), '')));
    END IF;
  END IF;

  IF NOT g.allow_extras THEN RETURN v_result; END IF;
  SELECT name INTO v_zone FROM pg_timezone_names WHERE name = c.timezone LIMIT 1;
  v_zone := coalesce(v_zone, 'Asia/Ho_Chi_Minh');
  v_result := v_result || jsonb_build_object('couple_name', c.relationship_name, 'timezone', v_zone);
  v_today := (now() AT TIME ZONE v_zone)::date;
  v_start := (c.start_date AT TIME ZONE v_zone)::date;
  IF v_start <= v_today THEN
    v_result := v_result || jsonb_build_object('love_days_count', v_today - v_start + 1, 'day_counter_label', c.day_counter_label,
      'day_counter_rollover_at', ((v_today + 1)::timestamp AT TIME ZONE v_zone));
  END IF;

  IF NOT coalesce(v_self.widget_location, true) OR NOT coalesce(v_other.widget_location, true) THEN RETURN v_result; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.location_grants WHERE user_id = v_partner AND couple_id = g.couple_id
    AND pair_version = g.pair_version AND mode <> 'private' AND revoked_at IS NULL AND (mode <> 'live' OR live_expires_at > now())) THEN
    RETURN v_result;
  END IF;
  SELECT * INTO v_fix FROM public.widget_current_fix(g.couple_id, g.pair_version, v_partner);
  IF NOT FOUND THEN
    -- An expired fix is distinct from a sharing grant that has never had a fix.
    IF EXISTS (SELECT 1 FROM public.latest_locations WHERE user_id = v_partner AND couple_id = g.couple_id AND pair_version = g.pair_version) THEN RETURN v_result; END IF;
    RETURN v_result || jsonb_build_object('location_state', 'waiting');
  END IF;
  IF v_fix.precision_level = 'precise' THEN
    SELECT s.name INTO v_label FROM public.saved_places s
    CROSS JOIN LATERAL (SELECT public.widget_location_distance(s.latitude, s.longitude, v_fix.latitude, v_fix.longitude) AS distance) d
    WHERE s.owner_id = v_partner AND s.couple_id = g.couple_id AND d.distance <= s.radius_meters
    ORDER BY d.distance, s.radius_meters, s.id LIMIT 1;
    v_label := coalesce(v_label, nullif(btrim(v_fix.place_label), ''));
    IF v_label ~ '[-+]?[0-9]+[.,][0-9]+\s*[,;]\s*[-+]?[0-9]+[.,][0-9]+' THEN v_label := NULL; END IF;
  END IF;
  v_fresh := v_fix.measured_at + interval '30 minutes';
  v_location_state := CASE WHEN v_fresh > now() THEN 'current' ELSE 'stale' END;
  IF v_fresh > now() AND coalesce(v_self.widget_distance, true) AND coalesce(v_other.widget_distance, true) THEN
    SELECT * INTO v_own FROM public.widget_current_fix(g.couple_id, g.pair_version, g.user_id);
    IF FOUND AND v_own.measured_at > now() - interval '30 minutes' THEN
      v_distance := public.widget_location_distance(v_own.latitude, v_own.longitude, v_fix.latitude, v_fix.longitude);
      v_distance_until := least(v_until, v_fix.expires_at, v_own.expires_at, v_fresh, v_own.measured_at + interval '30 minutes');
    END IF;
  END IF;
  RETURN v_result || jsonb_strip_nulls(jsonb_build_object('location_state', v_location_state,
    'partner_location_label', v_label, 'partner_location_updated_at', v_fix.measured_at,
    'location_expires_at', least(v_until, v_fix.expires_at), 'location_stale_at', v_fresh,
    'distance_meters', v_distance, 'distance_expires_at', v_distance_until));
END;
$$;

CREATE OR REPLACE FUNCTION public.revoke_widget_token(p_token_hash text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_id uuid;
BEGIN
  UPDATE public.widget_grants SET is_active = false, revoked_at = coalesce(revoked_at, now())
  WHERE token_hash = p_token_hash RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN false; END IF;
  UPDATE public.web_push_subscriptions SET is_active = false, revoked_at = coalesce(revoked_at, now()), updated_at = now()
  WHERE grant_id = v_id AND is_active;
  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.widget_rate_allowed(text, integer, integer),
  public.start_widget_pairing(text, text, text, text, text), public.claim_widget_pairing(uuid, text, text, boolean),
  public.eligible_widget_moments(uuid, integer, uuid, uuid, uuid), public.widget_current_fix(uuid, integer, uuid),
  public.widget_location_distance(double precision, double precision, double precision, double precision),
  public.read_widget_content(text, uuid), public.revoke_widget_token(text),
  public.approve_companion_pairing(text, text, boolean), public.widget_visibility(uuid, boolean, boolean, boolean, boolean),
  public.can_open_widget_moment(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.start_widget_pairing(text, text, text, text, text),
  public.claim_widget_pairing(uuid, text, text, boolean), public.read_widget_content(text, uuid), public.revoke_widget_token(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.approve_companion_pairing(text, text, boolean),
  public.widget_visibility(uuid, boolean, boolean, boolean, boolean), public.can_open_widget_moment(uuid, uuid) TO authenticated;
