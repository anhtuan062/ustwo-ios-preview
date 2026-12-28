-- One-time Chat media never gets a thumbnail path; the sender intentionally uploads no shared poster.
-- Safe for old clients: this only changes newly reserved media rows.
CREATE OR REPLACE FUNCTION public.reserve_media(
  p_couple_id UUID,
  p_media_kind TEXT,
  p_mime_type TEXT,
  p_byte_size BIGINT,
  p_duration_seconds DOUBLE PRECISION DEFAULT NULL,
  p_width INTEGER DEFAULT NULL,
  p_height INTEGER DEFAULT NULL,
  p_is_one_time BOOLEAN DEFAULT false,
  p_unlock_at TIMESTAMPTZ DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_pv INTEGER;
  v_id UUID := gen_random_uuid();
  v_path TEXT;
  v_thumb TEXT;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  IF p_mime_type NOT IN ('image/jpeg', 'image/png', 'image/heic', 'image/webp', 'video/mp4', 'video/quicktime', 'audio/mp4', 'audio/m4a', 'audio/aac') THEN
    RAISE EXCEPTION 'UNSUPPORTED_MIME_TYPE';
  END IF;
  IF p_byte_size <= 0 OR p_byte_size > 26214400 THEN
    RAISE EXCEPTION 'MEDIA_SIZE_OUT_OF_LIMIT';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);
  -- Non-sensitive opaque path: never contains email or coordinates
  v_path := p_couple_id::text || '/' || v_id::text || '/original';
  v_thumb := CASE WHEN NOT COALESCE(p_is_one_time, false)
                       AND p_media_kind IN ('photo', 'video', 'audio_photo', 'drawing', 'duo')
    THEN p_couple_id::text || '/' || v_id::text || '/thumb.jpg'
    ELSE NULL END;

  INSERT INTO public.media (
    id, couple_id, owner_id, pair_version, storage_path, thumbnail_path,
    media_kind, mime_type, byte_size, duration_seconds, width, height,
    status, is_one_time, unlock_at
  )
  VALUES (
    v_id, p_couple_id, v_uid, v_pv, v_path, v_thumb,
    p_media_kind, p_mime_type, p_byte_size, p_duration_seconds, p_width, p_height,
    'reserved', COALESCE(p_is_one_time, false), p_unlock_at
  );

  RETURN jsonb_build_object(
    'media_id', v_id,
    'storage_path', v_path,
    'thumbnail_path', v_thumb
  );
END;
$$;
