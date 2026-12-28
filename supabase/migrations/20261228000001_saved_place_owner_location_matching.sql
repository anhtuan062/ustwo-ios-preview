-- Return only the current partner's own matching saved-place name through the
-- already-authorized location RPC. No saved-place list, center, or radius is exposed.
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
    AND expires_at > now();

  IF NOT FOUND THEN
    RETURN jsonb_build_object('shared', true, 'mode', v_effective_mode, 'has_fix', false, 'matched_place_name', NULL);
  END IF;

  -- Precise matching requires a valid fresh fix and enough confidence to prove
  -- that the full reported accuracy circle is inside the owner's saved radius.
  IF v_loc.precision_level = 'precise'
     AND v_loc.latitude BETWEEN -90 AND 90
     AND v_loc.longitude BETWEEN -180 AND 180
     AND v_loc.accuracy_meters IS NOT NULL
     AND v_loc.accuracy_meters BETWEEN 0 AND 300
     AND v_loc.measured_at >= now() - interval '30 minutes'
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
    WHERE candidate.distance_meters + v_loc.accuracy_meters <= candidate.radius_meters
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
