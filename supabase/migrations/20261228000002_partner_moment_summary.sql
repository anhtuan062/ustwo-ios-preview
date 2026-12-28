-- C05: authorized aggregate for the partner moments sheet.
-- The caller can only receive the active partner's non-recalled media counts
-- for a couple they currently belong to.
CREATE OR REPLACE FUNCTION public.fetch_partner_moment_summary(p_couple_id UUID)
RETURNS TABLE(total_count BIGINT, photo_count BIGINT, video_count BIGINT)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_partner_id UUID;
  v_pair_version INTEGER;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_partner_id := public.active_partner_id(p_couple_id);
  v_pair_version := public.active_pair_version(p_couple_id);

  RETURN QUERY
  SELECT
    COUNT(*)::BIGINT,
    COUNT(*) FILTER (WHERE media.media_kind = 'photo')::BIGINT,
    COUNT(*) FILTER (WHERE media.media_kind = 'video')::BIGINT
  FROM public.moments AS moment
  JOIN public.media AS media ON media.id = moment.media_id
  WHERE moment.couple_id = p_couple_id
    AND moment.pair_version = v_pair_version
    AND moment.sender_id = v_partner_id
    AND moment.recalled_at IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.fetch_partner_moment_summary(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fetch_partner_moment_summary(UUID) TO authenticated;

-- The history grid needs video poster metadata without downloading a video or
-- changing the seen state when a thumbnail enters the viewport.
DROP FUNCTION IF EXISTS public.fetch_partner_moments_page(UUID, TIMESTAMPTZ, UUID, INTEGER);
CREATE FUNCTION public.fetch_partner_moments_page(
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
  is_seen BOOLEAN,
  media_kind TEXT,
  duration_seconds DOUBLE PRECISION
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_partner_id UUID;
  v_pair_version INTEGER;
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 30), 1), 100);
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_partner_id := public.active_partner_id(p_couple_id);
  v_pair_version := public.active_pair_version(p_couple_id);

  RETURN QUERY
  SELECT
    moment.id,
    moment.couple_id,
    moment.sender_id,
    moment.media_id,
    moment.caption,
    moment.allow_widget,
    moment.recalled_at,
    moment.created_at,
    (view_row.moment_id IS NOT NULL) AS is_seen,
    media.media_kind,
    media.duration_seconds
  FROM public.moments AS moment
  JOIN public.media AS media ON media.id = moment.media_id
  LEFT JOIN public.moment_views AS view_row
    ON view_row.viewer_id = v_uid
   AND view_row.couple_id = p_couple_id
   AND view_row.pair_version = v_pair_version
   AND view_row.moment_id = moment.id
  WHERE moment.couple_id = p_couple_id
    AND moment.pair_version = v_pair_version
    AND moment.sender_id = v_partner_id
    AND moment.recalled_at IS NULL
    AND (
      p_before_created_at IS NULL
      OR (moment.created_at, moment.id) < (
        p_before_created_at,
        COALESCE(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::UUID)
      )
    )
  ORDER BY moment.created_at DESC, moment.id DESC
  LIMIT v_limit;
END;
$$;

REVOKE ALL ON FUNCTION public.fetch_partner_moments_page(UUID, TIMESTAMPTZ, UUID, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fetch_partner_moments_page(UUID, TIMESTAMPTZ, UUID, INTEGER) TO authenticated;

-- Own archive paging is limited to auth.uid(); the client cannot request
-- another member's private sender stream by changing p_sender_id.
CREATE OR REPLACE FUNCTION public.fetch_own_moments_page(
  p_couple_id UUID,
  p_sender_id UUID,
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
  media_kind TEXT,
  duration_seconds DOUBLE PRECISION
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_pair_version INTEGER;
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 30), 1), 100);
BEGIN
  IF p_sender_id IS DISTINCT FROM v_uid OR NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_pair_version := public.active_pair_version(p_couple_id);
  RETURN QUERY
  SELECT
    moment.id,
    moment.couple_id,
    moment.sender_id,
    moment.media_id,
    moment.caption,
    moment.allow_widget,
    moment.recalled_at,
    moment.created_at,
    media.media_kind,
    media.duration_seconds
  FROM public.moments AS moment
  JOIN public.media AS media ON media.id = moment.media_id
  WHERE moment.couple_id = p_couple_id
    AND moment.pair_version = v_pair_version
    AND moment.sender_id = v_uid
    AND moment.recalled_at IS NULL
    AND (
      p_before_created_at IS NULL
      OR (moment.created_at, moment.id) < (
        p_before_created_at,
        COALESCE(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::UUID)
      )
    )
  ORDER BY moment.created_at DESC, moment.id DESC
  LIMIT v_limit;
END;
$$;

REVOKE ALL ON FUNCTION public.fetch_own_moments_page(UUID, UUID, TIMESTAMPTZ, UUID, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fetch_own_moments_page(UUID, UUID, TIMESTAMPTZ, UUID, INTEGER) TO authenticated;
