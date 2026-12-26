-- T01/T04: Presence, Statuses, Location Grants (with version & expiry), Latest Location (NO history table), Saved Places

CREATE TABLE IF NOT EXISTS public.statuses (
  user_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  preset TEXT CHECK (preset IN ('studying', 'busy', 'heading_home', 'free', 'sleeping', 'custom')),
  custom_text TEXT CHECK (custom_text IS NULL OR char_length(custom_text) <= 120),
  mood_emoji TEXT CHECK (mood_emoji IS NULL OR char_length(mood_emoji) <= 16),
  expires_at TIMESTAMPTZ,
  battery_level SMALLINT CHECK (battery_level IS NULL OR (battery_level BETWEEN 0 AND 100)),
  is_charging BOOLEAN,
  battery_measured_at TIMESTAMPTZ,
  activity_label TEXT CHECK (activity_label IS NULL OR char_length(activity_label) <= 40),
  last_active_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Location grant state per user: owner controls mode, precision, grant_version, live session expiry & previous_mode
CREATE TABLE IF NOT EXISTS public.location_grants (
  user_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL DEFAULT 1,
  mode TEXT NOT NULL DEFAULT 'private' CHECK (mode IN ('private', 'smart', 'battery_saver', 'live')),
  previous_mode TEXT NOT NULL DEFAULT 'private' CHECK (previous_mode IN ('private', 'smart', 'battery_saver')),
  precision_level TEXT NOT NULL DEFAULT 'approximate' CHECK (precision_level IN ('precise', 'approximate')),
  grant_version BIGINT NOT NULL DEFAULT 1 CHECK (grant_version >= 1),
  live_started_at TIMESTAMPTZ,
  live_expires_at TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Single latest location row per user (strictly NO location history table)
CREATE TABLE IF NOT EXISTS public.latest_locations (
  user_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  grant_version BIGINT NOT NULL,
  device_session_id UUID NOT NULL REFERENCES public.device_sessions(id) ON DELETE CASCADE,
  latitude DOUBLE PRECISION NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude DOUBLE PRECISION NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  accuracy_meters DOUBLE PRECISION NOT NULL CHECK (accuracy_meters >= 0),
  speed_mps DOUBLE PRECISION,
  heading_deg DOUBLE PRECISION,
  precision_level TEXT NOT NULL CHECK (precision_level IN ('precise', 'approximate')),
  place_label TEXT CHECK (place_label IS NULL OR char_length(place_label) <= 120),
  measured_at TIMESTAMPTZ NOT NULL,
  received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL
);

-- Familiar saved places (owner-controlled geofence notifications, not GPS history)
CREATE TABLE IF NOT EXISTS public.saved_places (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 80),
  latitude DOUBLE PRECISION NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude DOUBLE PRECISION NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  radius_meters DOUBLE PRECISION NOT NULL DEFAULT 150 CHECK (radius_meters BETWEEN 50 AND 1000),
  notify_on_arrive BOOLEAN NOT NULL DEFAULT false,
  notify_on_depart BOOLEAN NOT NULL DEFAULT false,
  arrive_note TEXT CHECK (arrive_note IS NULL OR char_length(arrive_note) <= 140),
  depart_note TEXT CHECK (depart_note IS NULL OR char_length(depart_note) <= 140),
  dwell_seconds INTEGER NOT NULL DEFAULT 90 CHECK (dwell_seconds BETWEEN 30 AND 600),
  cooldown_seconds INTEGER NOT NULL DEFAULT 900 CHECK (cooldown_seconds BETWEEN 300 AND 7200),
  last_event_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Live share invites (partner B can only INVITE A; B can never enable or extend A's live session)
CREATE TABLE IF NOT EXISTS public.live_location_invites (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  requester_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  target_user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  requested_minutes INTEGER NOT NULL CHECK (requested_minutes IN (15, 30, 60)),
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'declined', 'expired')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (now() + interval '15 minutes')
);

ALTER TABLE public.statuses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.location_grants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.latest_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.saved_places ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_location_invites ENABLE ROW LEVEL SECURITY;

-- Statuses: owner full access; partner reads via active couple (RPC filters battery/activity per sharing_settings)
CREATE POLICY statuses_owner_all ON public.statuses
  FOR ALL TO authenticated
  USING (user_id = auth.uid() AND public.has_active_device_session(auth.uid()))
  WITH CHECK (user_id = auth.uid() AND public.has_active_device_session(auth.uid()));

CREATE POLICY statuses_partner_read ON public.statuses
  FOR SELECT TO authenticated
  USING (public.is_active_couple_member(couple_id));

-- Location grants: owner sees own; partner sees ONLY via read_partner_location RPC (never direct table bypass)
CREATE POLICY location_grants_owner_select ON public.location_grants
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() AND public.has_active_device_session(auth.uid()));

-- latest_locations: NO direct SELECT policy for partner! Forces all partner reads through read_partner_location RPC
CREATE POLICY latest_locations_owner_select ON public.latest_locations
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() AND public.has_active_device_session(auth.uid()));

-- saved_places: owner manages own places; partner can see place names only when owner enables arrive/depart alerts
CREATE POLICY saved_places_owner_all ON public.saved_places
  FOR ALL TO authenticated
  USING (owner_id = auth.uid() AND public.has_active_device_session(auth.uid()))
  WITH CHECK (owner_id = auth.uid() AND public.has_active_device_session(auth.uid()));

CREATE POLICY live_invites_member_access ON public.live_location_invites
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id) AND requester_id = auth.uid() AND target_user_id <> auth.uid());

-- ============================================================================
-- Location & Sharing RPCs (Server-Enforced Owner, Grant Version & Expiry)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.update_sharing(
  p_couple_id UUID,
  p_mode TEXT,
  p_precision TEXT DEFAULT 'approximate',
  p_share_battery BOOLEAN DEFAULT NULL,
  p_share_charging BOOLEAN DEFAULT NULL,
  p_share_activity BOOLEAN DEFAULT NULL,
  p_share_last_active BOOLEAN DEFAULT NULL,
  p_share_read_receipts BOOLEAN DEFAULT NULL,
  p_allow_widget_photos BOOLEAN DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_pv INTEGER;
  v_grant public.location_grants%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  IF p_mode NOT IN ('private', 'smart', 'battery_saver') THEN
    RAISE EXCEPTION 'USE_START_LIVE_FOR_LIVE_MODE';
  END IF;
  IF p_precision NOT IN ('precise', 'approximate') THEN
    RAISE EXCEPTION 'INVALID_PRECISION';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);

  INSERT INTO public.sharing_settings (
    user_id, couple_id, location_mode, location_precision,
    share_battery, share_charging, share_activity, share_last_active,
    share_read_receipts, allow_widget_photos, updated_at
  )
  VALUES (
    v_uid, p_couple_id, p_mode, p_precision,
    COALESCE(p_share_battery, false), COALESCE(p_share_charging, false),
    COALESCE(p_share_activity, false), COALESCE(p_share_last_active, false),
    COALESCE(p_share_read_receipts, true), COALESCE(p_allow_widget_photos, true), now()
  )
  ON CONFLICT (user_id) DO UPDATE SET
    couple_id = EXCLUDED.couple_id,
    location_mode = EXCLUDED.location_mode,
    location_precision = EXCLUDED.location_precision,
    share_battery = COALESCE(p_share_battery, public.sharing_settings.share_battery),
    share_charging = COALESCE(p_share_charging, public.sharing_settings.share_charging),
    share_activity = COALESCE(p_share_activity, public.sharing_settings.share_activity),
    share_last_active = COALESCE(p_share_last_active, public.sharing_settings.share_last_active),
    share_read_receipts = COALESCE(p_share_read_receipts, public.sharing_settings.share_read_receipts),
    allow_widget_photos = COALESCE(p_allow_widget_photos, public.sharing_settings.allow_widget_photos),
    updated_at = now();

  INSERT INTO public.location_grants (user_id, couple_id, pair_version, mode, previous_mode, precision_level, grant_version, live_started_at, live_expires_at, revoked_at)
  VALUES (v_uid, p_couple_id, v_pv, p_mode, p_mode, p_precision, 1, NULL, NULL, CASE WHEN p_mode = 'private' THEN now() ELSE NULL END)
  ON CONFLICT (user_id) DO UPDATE SET
    couple_id = p_couple_id,
    pair_version = v_pv,
    mode = p_mode,
    previous_mode = p_mode,
    precision_level = p_precision,
    grant_version = public.location_grants.grant_version + 1,
    live_started_at = NULL,
    live_expires_at = NULL,
    revoked_at = CASE WHEN p_mode = 'private' THEN now() ELSE NULL END,
    updated_at = now()
  RETURNING * INTO v_grant;

  IF p_mode = 'private' THEN
    DELETE FROM public.latest_locations WHERE user_id = v_uid;
  END IF;

  RETURN jsonb_build_object(
    'mode', v_grant.mode,
    'precision_level', v_grant.precision_level,
    'grant_version', v_grant.grant_version
  );
END;
$$;

-- Start live location session (ONLY self can start/extend, 15/30/60 minutes, remembers previous_mode)
CREATE OR REPLACE FUNCTION public.start_live(
  p_couple_id UUID,
  p_duration_minutes INTEGER,
  p_precision TEXT DEFAULT 'precise'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_pv INTEGER;
  v_prev TEXT := 'private';
  v_grant public.location_grants%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  IF p_duration_minutes NOT IN (15, 30, 60) THEN
    RAISE EXCEPTION 'INVALID_LIVE_DURATION';
  END IF;
  IF p_precision NOT IN ('precise', 'approximate') THEN
    RAISE EXCEPTION 'INVALID_PRECISION';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);

  SELECT CASE WHEN mode = 'live' THEN previous_mode ELSE mode END
  INTO v_prev
  FROM public.location_grants
  WHERE user_id = v_uid;

  v_prev := COALESCE(v_prev, 'private');

  INSERT INTO public.location_grants (
    user_id, couple_id, pair_version, mode, previous_mode, precision_level,
    grant_version, live_started_at, live_expires_at, revoked_at
  )
  VALUES (
    v_uid, p_couple_id, v_pv, 'live', v_prev, p_precision,
    1, now(), now() + make_interval(mins => p_duration_minutes), NULL
  )
  ON CONFLICT (user_id) DO UPDATE SET
    couple_id = p_couple_id,
    pair_version = v_pv,
    mode = 'live',
    previous_mode = v_prev,
    precision_level = p_precision,
    grant_version = public.location_grants.grant_version + 1,
    live_started_at = now(),
    live_expires_at = now() + make_interval(mins => p_duration_minutes),
    revoked_at = NULL,
    updated_at = now()
  RETURNING * INTO v_grant;

  INSERT INTO public.sharing_settings (user_id, couple_id, location_mode, location_precision, updated_at)
  VALUES (v_uid, p_couple_id, 'live', p_precision, now())
  ON CONFLICT (user_id) DO UPDATE SET location_mode = 'live', location_precision = p_precision, updated_at = now();

  RETURN jsonb_build_object(
    'mode', v_grant.mode,
    'previous_mode', v_grant.previous_mode,
    'grant_version', v_grant.grant_version,
    'live_expires_at', v_grant.live_expires_at
  );
END;
$$;

-- Stop sharing immediately (reverts to private or previous_mode if stopping live early)
CREATE OR REPLACE FUNCTION public.stop_sharing(
  p_couple_id UUID,
  p_revert_to_previous BOOLEAN DEFAULT false,
  p_min_grant_version BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_grant public.location_grants%ROWTYPE;
  v_next_mode TEXT;
  v_next_version BIGINT;
BEGIN
  IF v_uid IS NULL OR NOT public.has_active_device_session(v_uid) THEN
    RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED';
  END IF;

  SELECT * INTO v_grant FROM public.location_grants WHERE user_id = v_uid FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('mode', 'private', 'grant_version', 1);
  END IF;

  IF p_revert_to_previous AND v_grant.mode = 'live' THEN
    v_next_mode := v_grant.previous_mode;
  ELSE
    v_next_mode := 'private';
  END IF;

  v_next_version := GREATEST(v_grant.grant_version + 1, COALESCE(p_min_grant_version, 0));

  UPDATE public.location_grants
  SET mode = v_next_mode,
      grant_version = v_next_version,
      live_started_at = NULL,
      live_expires_at = NULL,
      revoked_at = CASE WHEN v_next_mode = 'private' THEN now() ELSE NULL END,
      updated_at = now()
  WHERE user_id = v_uid
  RETURNING * INTO v_grant;

  UPDATE public.sharing_settings
  SET location_mode = v_next_mode, updated_at = now()
  WHERE user_id = v_uid;

  IF v_next_mode = 'private' THEN
    DELETE FROM public.latest_locations WHERE user_id = v_uid;
  END IF;

  RETURN jsonb_build_object(
    'mode', v_grant.mode,
    'grant_version', v_grant.grant_version,
    'revoked_at', v_grant.revoked_at
  );
END;
$$;

-- Publish latest location: rejects stale grant_version, old device, expired live session, or private mode (AC09/AC10)
CREATE OR REPLACE FUNCTION public.publish_location(
  p_couple_id UUID,
  p_grant_version BIGINT,
  p_latitude DOUBLE PRECISION,
  p_longitude DOUBLE PRECISION,
  p_accuracy_meters DOUBLE PRECISION,
  p_measured_at TIMESTAMPTZ,
  p_speed_mps DOUBLE PRECISION DEFAULT NULL,
  p_heading_deg DOUBLE PRECISION DEFAULT NULL,
  p_place_label TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_ds UUID := public.current_device_session_id();
  v_pv INTEGER;
  v_grant public.location_grants%ROWTYPE;
  v_effective_mode TEXT;
  v_ttl INTERVAL;
  v_lat DOUBLE PRECISION := p_latitude;
  v_lng DOUBLE PRECISION := p_longitude;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);

  SELECT * INTO v_grant
  FROM public.location_grants
  WHERE user_id = v_uid AND couple_id = p_couple_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'LOCATION_GRANT_NOT_FOUND';
  END IF;

  -- Check pair_version & grant_version monotonicity (blocks offline queued old packets after stop_sharing!)
  IF v_grant.pair_version <> v_pv OR p_grant_version < v_grant.grant_version THEN
    RETURN jsonb_build_object('accepted', false, 'reason', 'STALE_GRANT_VERSION', 'current_grant_version', v_grant.grant_version);
  END IF;

  -- Auto-expire live session on server clock even if app was killed (AC09)
  v_effective_mode := v_grant.mode;
  IF v_grant.mode = 'live' AND v_grant.live_expires_at IS NOT NULL AND now() >= v_grant.live_expires_at THEN
    v_effective_mode := v_grant.previous_mode;
    UPDATE public.location_grants
    SET mode = v_effective_mode,
        live_started_at = NULL,
        live_expires_at = NULL,
        revoked_at = CASE WHEN v_effective_mode = 'private' THEN now() ELSE NULL END,
        updated_at = now()
    WHERE user_id = v_uid;

    IF v_effective_mode = 'private' THEN
      DELETE FROM public.latest_locations WHERE user_id = v_uid;
      RETURN jsonb_build_object('accepted', false, 'reason', 'LIVE_SESSION_EXPIRED');
    END IF;
  END IF;

  IF v_effective_mode = 'private' THEN
    DELETE FROM public.latest_locations WHERE user_id = v_uid;
    RETURN jsonb_build_object('accepted', false, 'reason', 'SHARING_DISABLED');
  END IF;

  -- Reject stale measurement older than 2 hours
  IF p_measured_at < now() - interval '2 hours' OR p_measured_at > now() + interval '5 minutes' THEN
    RETURN jsonb_build_object('accepted', false, 'reason', 'MEASUREMENT_OUT_OF_WINDOW');
  END IF;

  -- Server-side defense-in-depth fuzzing if precision_level = approximate (~500m grid)
  IF v_grant.precision_level = 'approximate' THEN
    v_lat := round((v_lat / 0.005)::numeric) * 0.005;
    v_lng := round((v_lng / 0.005)::numeric) * 0.005;
  END IF;

  v_ttl := CASE
    WHEN v_effective_mode = 'live' THEN interval '5 minutes'
    WHEN v_effective_mode = 'smart' THEN interval '45 minutes'
    ELSE interval '90 minutes'
  END;

  INSERT INTO public.latest_locations (
    user_id, couple_id, pair_version, grant_version, device_session_id,
    latitude, longitude, accuracy_meters, speed_mps, heading_deg,
    precision_level, place_label, measured_at, received_at, expires_at
  )
  VALUES (
    v_uid, p_couple_id, v_pv, v_grant.grant_version, v_ds,
    v_lat, v_lng, p_accuracy_meters,
    CASE WHEN v_grant.precision_level = 'precise' THEN p_speed_mps ELSE NULL END,
    CASE WHEN v_grant.precision_level = 'precise' THEN p_heading_deg ELSE NULL END,
    v_grant.precision_level, p_place_label, p_measured_at, now(),
    LEAST(now() + v_ttl, COALESCE(v_grant.live_expires_at, now() + v_ttl))
  )
  ON CONFLICT (user_id) DO UPDATE SET
    couple_id = EXCLUDED.couple_id,
    pair_version = EXCLUDED.pair_version,
    grant_version = EXCLUDED.grant_version,
    device_session_id = EXCLUDED.device_session_id,
    latitude = EXCLUDED.latitude,
    longitude = EXCLUDED.longitude,
    accuracy_meters = EXCLUDED.accuracy_meters,
    speed_mps = EXCLUDED.speed_mps,
    heading_deg = EXCLUDED.heading_deg,
    precision_level = EXCLUDED.precision_level,
    place_label = EXCLUDED.place_label,
    measured_at = EXCLUDED.measured_at,
    received_at = EXCLUDED.received_at,
    expires_at = EXCLUDED.expires_at;

  RETURN jsonb_build_object('accepted', true, 'mode', v_effective_mode, 'grant_version', v_grant.grant_version);
END;
$$;

-- Read partner location with server-side grant, live-expiry, and view-expiry checks (AC09/AC10/AC11)
CREATE OR REPLACE FUNCTION public.read_partner_location(p_couple_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_partner_id UUID;
  v_pv INTEGER;
  v_grant public.location_grants%ROWTYPE;
  v_loc public.latest_locations%ROWTYPE;
  v_effective_mode TEXT;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_partner_id := public.active_partner_id(p_couple_id);
  v_pv := public.active_pair_version(p_couple_id);

  SELECT * INTO v_grant
  FROM public.location_grants
  WHERE user_id = v_partner_id AND couple_id = p_couple_id;

  IF NOT FOUND OR v_grant.pair_version <> v_pv THEN
    RETURN jsonb_build_object('shared', false, 'reason', 'NOT_SHARED');
  END IF;

  v_effective_mode := v_grant.mode;
  IF v_grant.mode = 'live' AND v_grant.live_expires_at IS NOT NULL AND now() >= v_grant.live_expires_at THEN
    v_effective_mode := v_grant.previous_mode;
    UPDATE public.location_grants
    SET mode = v_effective_mode,
        live_started_at = NULL,
        live_expires_at = NULL,
        revoked_at = CASE WHEN v_effective_mode = 'private' THEN now() ELSE NULL END,
        updated_at = now()
    WHERE user_id = v_partner_id;

    IF v_effective_mode = 'private' THEN
      DELETE FROM public.latest_locations WHERE user_id = v_partner_id;
    END IF;
  END IF;

  IF v_effective_mode = 'private' THEN
    RETURN jsonb_build_object('shared', false, 'mode', 'private');
  END IF;

  SELECT * INTO v_loc
  FROM public.latest_locations
  WHERE user_id = v_partner_id
    AND couple_id = p_couple_id
    AND pair_version = v_pv
    AND grant_version = v_grant.grant_version
    AND expires_at > now();

  IF NOT FOUND THEN
    RETURN jsonb_build_object('shared', true, 'mode', v_effective_mode, 'has_fix', false);
  END IF;

  RETURN jsonb_build_object(
    'shared', true,
    'has_fix', true,
    'mode', v_effective_mode,
    'precision_level', v_loc.precision_level,
    'latitude', v_loc.latitude,
    'longitude', v_loc.longitude,
    'accuracy_meters', v_loc.accuracy_meters,
    'speed_mps', v_loc.speed_mps,
    'heading_deg', v_loc.heading_deg,
    'place_label', v_loc.place_label,
    'measured_at', v_loc.measured_at,
    'received_at', v_loc.received_at,
    'expires_at', v_loc.expires_at,
    'live_expires_at', CASE WHEN v_effective_mode = 'live' THEN v_grant.live_expires_at ELSE NULL END
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_sharing(UUID, TEXT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_sharing(UUID, TEXT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN) TO authenticated;

REVOKE ALL ON FUNCTION public.start_live(UUID, INTEGER, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.start_live(UUID, INTEGER, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.stop_sharing(UUID, BOOLEAN, BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.stop_sharing(UUID, BOOLEAN, BIGINT) TO authenticated;

REVOKE ALL ON FUNCTION public.publish_location(UUID, BIGINT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TIMESTAMPTZ, DOUBLE PRECISION, DOUBLE PRECISION, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publish_location(UUID, BIGINT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TIMESTAMPTZ, DOUBLE PRECISION, DOUBLE PRECISION, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.read_partner_location(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.read_partner_location(UUID) TO authenticated;
