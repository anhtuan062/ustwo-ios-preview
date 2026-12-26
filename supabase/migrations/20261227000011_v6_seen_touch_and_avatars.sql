-- V6 Migration: Moment Seen Tracking (Viewer-Private), Cursor Pagination, Moment->Message Lookup,
-- Extended Touch Kinds ('note'), Dedicated Simultaneous Touch Presence, and Avatar/Cover Update RPCs.
-- Fully backward compatible with existing migrations 000001..000010.
-- Rollback (zero data loss): DROP RPCs & tables created below; existing tables retain all rows.

-- 1. Viewer-private per-moment seen state (never leaks viewer history to partner; scoped by pair_version)
CREATE TABLE IF NOT EXISTS public.moment_views (
  viewer_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  moment_id UUID NOT NULL REFERENCES public.moments(id) ON DELETE CASCADE,
  seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (viewer_id, couple_id, pair_version, moment_id)
);

CREATE INDEX IF NOT EXISTS idx_moment_views_viewer_couple
  ON public.moment_views(viewer_id, couple_id, pair_version, seen_at DESC);

ALTER TABLE public.moment_views ENABLE ROW LEVEL SECURITY;

-- Strict owner-only RLS: partner can NEVER read viewer's seen history
DROP POLICY IF EXISTS moment_views_owner_select ON public.moment_views;
CREATE POLICY moment_views_owner_select ON public.moment_views
  FOR SELECT TO authenticated
  USING (viewer_id = auth.uid() AND public.is_active_couple_member(couple_id));

DROP POLICY IF EXISTS moment_views_owner_insert ON public.moment_views;
CREATE POLICY moment_views_owner_insert ON public.moment_views
  FOR INSERT TO authenticated
  WITH CHECK (viewer_id = auth.uid() AND public.is_active_couple_member(couple_id));

-- Stable composite index for cursor pagination of partner moments
CREATE INDEX IF NOT EXISTS idx_moments_couple_sender_cursor
  ON public.moments(couple_id, sender_id, created_at DESC, id DESC)
  WHERE recalled_at IS NULL;

-- 2. Mark a single authorized partner moment as seen (idempotent on reconnect/retry)
CREATE OR REPLACE FUNCTION public.mark_moment_seen(
  p_couple_id UUID,
  p_moment_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_pv INTEGER;
  v_moment public.moments%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);

  SELECT * INTO v_moment
  FROM public.moments
  WHERE id = p_moment_id
    AND couple_id = p_couple_id
    AND pair_version = v_pv
    AND recalled_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'MOMENT_NOT_FOUND_OR_REVOKED';
  END IF;

  INSERT INTO public.moment_views (viewer_id, couple_id, pair_version, moment_id)
  VALUES (v_uid, p_couple_id, v_pv, p_moment_id)
  ON CONFLICT (viewer_id, couple_id, pair_version, moment_id) DO NOTHING;

  RETURN jsonb_build_object('seen', true, 'moment_id', p_moment_id);
END;
$$;

REVOKE ALL ON FUNCTION public.mark_moment_seen(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_moment_seen(UUID, UUID) TO authenticated;

-- 3. Count ALL authorized unseen partner moments across full history (not limited to first 60!)
CREATE OR REPLACE FUNCTION public.fetch_unseen_partner_moments_count(
  p_couple_id UUID
)
RETURNS INTEGER
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_partner_id UUID;
  v_pv INTEGER;
  v_count INTEGER;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);
  v_partner_id := public.active_partner_id(p_couple_id);

  SELECT COUNT(*)::INTEGER INTO v_count
  FROM public.moments m
  LEFT JOIN public.moment_views v
    ON v.viewer_id = v_uid
   AND v.couple_id = p_couple_id
   AND v.pair_version = v_pv
   AND v.moment_id = m.id
  WHERE m.couple_id = p_couple_id
    AND m.pair_version = v_pv
    AND m.sender_id = v_partner_id
    AND m.recalled_at IS NULL
    AND v.moment_id IS NULL;

  RETURN COALESCE(v_count, 0);
END;
$$;

REVOKE ALL ON FUNCTION public.fetch_unseen_partner_moments_count(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fetch_unseen_partner_moments_count(UUID) TO authenticated;

-- 4. Stable cursor-paginated partner moments page with per-viewer seen flag
CREATE OR REPLACE FUNCTION public.fetch_partner_moments_page(
  p_couple_id UUID,
  p_before_created_at TIMESTAMPTZ DEFAULT NULL,
  p_before_id UUID DEFAULT NULL,
  p_limit INTEGER DEFAULT 30
)
RETURNS TABLE (
  id UUID,
  couple_id UUID,
  sender_id UUID,
  media_id UUID,
  caption TEXT,
  allow_widget BOOLEAN,
  recalled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ,
  is_seen BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_partner_id UUID;
  v_pv INTEGER;
  v_lim INTEGER := LEAST(GREATEST(COALESCE(p_limit, 30), 1), 100);
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);
  v_partner_id := public.active_partner_id(p_couple_id);

  RETURN QUERY
  SELECT
    m.id, m.couple_id, m.sender_id, m.media_id, m.caption, m.allow_widget, m.recalled_at, m.created_at,
    (v.moment_id IS NOT NULL) AS is_seen
  FROM public.moments m
  LEFT JOIN public.moment_views v
    ON v.viewer_id = v_uid
   AND v.couple_id = p_couple_id
   AND v.pair_version = v_pv
   AND v.moment_id = m.id
  WHERE m.couple_id = p_couple_id
    AND m.pair_version = v_pv
    AND m.sender_id = v_partner_id
    AND m.recalled_at IS NULL
    AND (
      p_before_created_at IS NULL
      OR (m.created_at, m.id) < (p_before_created_at, COALESCE(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid))
    )
  ORDER BY m.created_at DESC, m.id DESC
  LIMIT v_lim;
END;
$$;

REVOKE ALL ON FUNCTION public.fetch_partner_moments_page(UUID, TIMESTAMPTZ, UUID, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fetch_partner_moments_page(UUID, TIMESTAMPTZ, UUID, INTEGER) TO authenticated;

-- 5. Resolve real linked chat message for any moment (even outside the latest 120 chat messages window!)
CREATE OR REPLACE FUNCTION public.find_message_by_moment(
  p_couple_id UUID,
  p_moment_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_pv INTEGER;
  v_msg_id UUID;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);

  SELECT id INTO v_msg_id
  FROM public.messages
  WHERE couple_id = p_couple_id
    AND pair_version = v_pv
    AND moment_id = p_moment_id
    AND recalled_at IS NULL
  ORDER BY seq ASC
  LIMIT 1;

  RETURN v_msg_id;
END;
$$;

REVOKE ALL ON FUNCTION public.find_message_by_moment(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.find_message_by_moment(UUID, UUID) TO authenticated;

-- 6. Fix Section 7.1 Contract Bug: allow 'note' in touch_events.kind (keep 'simultaneous' OUT of touch_events!)
ALTER TABLE public.touch_events DROP CONSTRAINT IF EXISTS touch_events_kind_check;
ALTER TABLE public.touch_events
  ADD CONSTRAINT touch_events_kind_check
  CHECK (kind IN ('miss', 'hug', 'kiss', 'heart', 'poke', 'pat', 'makeup', 'note', 'date_invite', 'cheer', 'goodnight', 'goodmorning'));

-- 7. Dedicated ephemeral simultaneous touch presence (separate from touch_events, rate limits & push spam!)
CREATE TABLE IF NOT EXISTS public.touch_presence (
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  is_holding BOOLEAN NOT NULL DEFAULT false,
  expires_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (couple_id, user_id)
);

ALTER TABLE public.touch_presence ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS touch_presence_member_select ON public.touch_presence;
CREATE POLICY touch_presence_member_select ON public.touch_presence
  FOR SELECT TO authenticated
  USING (public.is_active_couple_member(couple_id));

CREATE OR REPLACE FUNCTION public.set_touch_presence(
  p_couple_id UUID,
  p_holding BOOLEAN,
  p_ttl_seconds INTEGER DEFAULT 15
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_partner_id UUID;
  v_pv INTEGER;
  v_ttl INTEGER := LEAST(GREATEST(COALESCE(p_ttl_seconds, 15), 3), 30);
  v_partner_holding BOOLEAN := false;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);
  v_partner_id := public.active_partner_id(p_couple_id);

  INSERT INTO public.touch_presence (couple_id, user_id, pair_version, is_holding, expires_at, updated_at)
  VALUES (
    p_couple_id,
    v_uid,
    v_pv,
    COALESCE(p_holding, false),
    CASE WHEN COALESCE(p_holding, false) THEN now() + make_interval(secs => v_ttl) ELSE now() END,
    now()
  )
  ON CONFLICT (couple_id, user_id) DO UPDATE SET
    pair_version = EXCLUDED.pair_version,
    is_holding = EXCLUDED.is_holding,
    expires_at = EXCLUDED.expires_at,
    updated_at = now();

  SELECT EXISTS (
    SELECT 1 FROM public.touch_presence
    WHERE couple_id = p_couple_id
      AND user_id = v_partner_id
      AND pair_version = v_pv
      AND is_holding = true
      AND expires_at > now()
  ) INTO v_partner_holding;

  RETURN jsonb_build_object(
    'partner_holding', v_partner_holding,
    'matched', (COALESCE(p_holding, false) AND v_partner_holding),
    'updated_at', now()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_touch_presence(UUID, BOOLEAN, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_touch_presence(UUID, BOOLEAN, INTEGER) TO authenticated;

-- 8. Authorized profile avatar & couple cover update RPCs (independent of Home moments!)
CREATE OR REPLACE FUNCTION public.update_profile_avatar(
  p_media_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'UNAUTHENTICATED';
  END IF;

  IF p_media_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.media
      WHERE id = p_media_id AND owner_id = auth.uid() AND is_one_time = false
    ) THEN
      RAISE EXCEPTION 'INVALID_AVATAR_MEDIA';
    END IF;
  END IF;

  UPDATE public.profiles
  SET avatar_media_id = p_media_id, updated_at = now()
  WHERE id = auth.uid();
END;
$$;

REVOKE ALL ON FUNCTION public.update_profile_avatar(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_profile_avatar(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.update_couple_cover(
  p_couple_id UUID,
  p_media_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  IF p_media_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.media
      WHERE id = p_media_id AND couple_id = p_couple_id AND is_one_time = false
    ) THEN
      RAISE EXCEPTION 'INVALID_COVER_MEDIA';
    END IF;
  END IF;

  UPDATE public.couples
  SET cover_media_id = p_media_id, updated_at = now()
  WHERE id = p_couple_id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_couple_cover(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_couple_cover(UUID, UUID) TO authenticated;
