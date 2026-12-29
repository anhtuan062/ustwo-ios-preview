-- Keep showing the partner's last-known location while continuous sharing
-- (smart / battery_saver) remains active, even when the previous fix has aged
-- past its freshness TTL. Explicit revocation (private / stop_sharing / unpair)
-- and expired live sessions still immediately hide and delete location data.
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
  v_matched_place_name TEXT;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  -- Resolve the owner from the active pair on the server; never accept an owner
  -- or arbitrary coordinate from the viewer as a matching input.
  v_partner_id := public.active_partner_id(p_couple_id);
  v_pv := public.active_pair_version(p_couple_id);

  SELECT * INTO v_grant
  FROM public.location_grants
  WHERE user_id = v_partner_id AND couple_id = p_couple_id;

  IF NOT FOUND OR v_grant.pair_version <> v_pv THEN
    RETURN jsonb_build_object('shared', false, 'reason', 'NOT_SHARED', 'matched_place_name', NULL);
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
    RETURN jsonb_build_object('shared', false, 'mode', 'private', 'matched_place_name', NULL);
  END IF;

  SELECT * INTO v_loc
  FROM public.latest_locations
  WHERE user_id = v_partner_id
    AND couple_id = p_couple_id
    AND pair_version = v_pv
    AND grant_version = v_grant.grant_version
    AND (v_effective_mode <> 'live' OR expires_at > now());

  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'shared', true,
      'mode', v_effective_mode,
      'precision_level', v_grant.precision_level,
      'has_fix', false,
      'matched_place_name', NULL
    );
  END IF;

  -- Precise matching supports both fresh and last-known continuous-sharing fixes
  -- and indoor Wi-Fi GPS accuracy (up to 300m) when the reported point lies inside the saved radius.
  IF v_loc.precision_level = 'precise'
     AND v_loc.latitude BETWEEN -90 AND 90
     AND v_loc.longitude BETWEEN -180 AND 180
     AND v_loc.accuracy_meters IS NOT NULL
     AND v_loc.accuracy_meters BETWEEN 0 AND 300
     AND v_loc.measured_at <= now() + interval '60 seconds' THEN
    SELECT candidate.name INTO v_matched_place_name
    FROM (
      SELECT
        sp.id,
        sp.name,
        sp.radius_meters,
        2.0 * 6371008.8 * asin(least(1.0, sqrt(greatest(0.0,
          power(sin(radians(sp.latitude - v_loc.latitude) / 2.0), 2.0)
          + cos(radians(v_loc.latitude)) * cos(radians(sp.latitude))
          * power(sin(radians(sp.longitude - v_loc.longitude) / 2.0), 2.0)
        )))) AS distance_meters
      FROM public.saved_places AS sp
      WHERE sp.owner_id = v_partner_id
        AND sp.couple_id = p_couple_id
        AND sp.latitude BETWEEN -90 AND 90
        AND sp.longitude BETWEEN -180 AND 180
        AND sp.radius_meters BETWEEN 50 AND 1000
        AND char_length(trim(sp.name)) BETWEEN 1 AND 80
    ) AS candidate
    WHERE candidate.distance_meters <= candidate.radius_meters
    ORDER BY candidate.distance_meters ASC, candidate.radius_meters ASC, candidate.id ASC
    LIMIT 1;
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
    -- A precise address supplied before approximate-coordinate fuzzing can be
    -- more revealing than the allowed location. Keep it hidden in that mode.
    'place_label', CASE WHEN v_loc.precision_level = 'precise' THEN v_loc.place_label ELSE NULL END,
    'matched_place_name', v_matched_place_name,
    'measured_at', v_loc.measured_at,
    'received_at', v_loc.received_at,
    'expires_at', v_loc.expires_at,
    'live_expires_at', CASE WHEN v_effective_mode = 'live' THEN v_grant.live_expires_at ELSE NULL END
  );
END;
$$;

REVOKE ALL ON FUNCTION public.read_partner_location(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.read_partner_location(UUID) TO authenticated;

-- Preserve grant_version on idempotent sharing updates (app relaunch or unrelated
-- toggles like read receipts / widget / battery) so the partner's last-known
-- location remains visible. Any actual change to couple, pair_version, mode,
-- precision_level, or revocation to private still bumps grant_version.
CREATE OR REPLACE FUNCTION public.update_sharing(
  p_couple_id UUID,
  p_mode TEXT,
  p_precision TEXT DEFAULT 'approximate',
  p_share_battery BOOLEAN DEFAULT NULL,
  p_share_charging BOOLEAN DEFAULT NULL,
  p_share_activity BOOLEAN DEFAULT NULL,
  p_share_last_active BOOLEAN DEFAULT NULL,
  p_share_read_receipts BOOLEAN DEFAULT NULL,
  p_allow_widget_photos BOOLEAN DEFAULT NULL,
  p_notify_preview BOOLEAN DEFAULT NULL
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

  IF p_mode NOT IN ('private', 'battery_saver', 'smart', 'live') THEN
    RAISE EXCEPTION 'INVALID_SHARING_MODE';
  END IF;

  IF p_precision NOT IN ('precise', 'approximate') THEN
    RAISE EXCEPTION 'INVALID_PRECISION';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);

  INSERT INTO public.sharing_settings (
    user_id, couple_id, location_mode, location_precision,
    share_battery, share_charging, share_activity, share_last_active,
    share_read_receipts, allow_widget_photos, notify_preview, updated_at
  )
  VALUES (
    v_uid, p_couple_id, p_mode, p_precision,
    COALESCE(p_share_battery, false), COALESCE(p_share_charging, false),
    COALESCE(p_share_activity, false), COALESCE(p_share_last_active, false),
    COALESCE(p_share_read_receipts, true), COALESCE(p_allow_widget_photos, true),
    COALESCE(p_notify_preview, false), now()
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
    notify_preview = COALESCE(p_notify_preview, public.sharing_settings.notify_preview),
    updated_at = now();

  INSERT INTO public.location_grants (user_id, couple_id, pair_version, mode, previous_mode, precision_level, grant_version, live_started_at, live_expires_at, revoked_at)
  VALUES (v_uid, p_couple_id, v_pv, p_mode, p_mode, p_precision, 1, NULL, NULL, CASE WHEN p_mode = 'private' THEN now() ELSE NULL END)
  ON CONFLICT (user_id) DO UPDATE SET
    couple_id = p_couple_id,
    pair_version = v_pv,
    mode = p_mode,
    previous_mode = p_mode,
    precision_level = p_precision,
    grant_version = CASE
      WHEN p_mode = 'private'
        OR public.location_grants.couple_id IS DISTINCT FROM p_couple_id
        OR public.location_grants.pair_version IS DISTINCT FROM v_pv
        OR public.location_grants.mode IS DISTINCT FROM p_mode
        OR public.location_grants.precision_level IS DISTINCT FROM p_precision
      THEN public.location_grants.grant_version + 1
      ELSE public.location_grants.grant_version
    END,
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

REVOKE ALL ON FUNCTION public.update_sharing(UUID, TEXT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_sharing(UUID, TEXT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN) TO authenticated;

-- Allow longer Chat videos (up to 10 minutes within the existing 25 MB byte limit)
-- while keeping voice messages capped at 180 seconds.
ALTER TABLE public.media DROP CONSTRAINT IF EXISTS media_duration_seconds_check;
ALTER TABLE public.media ADD CONSTRAINT media_duration_seconds_check
  CHECK (
    duration_seconds IS NULL
    OR (
      duration_seconds >= 0
      AND (
        (media_kind = 'video' AND duration_seconds <= 600)
        OR (media_kind <> 'video' AND duration_seconds <= 180)
      )
    )
  );
