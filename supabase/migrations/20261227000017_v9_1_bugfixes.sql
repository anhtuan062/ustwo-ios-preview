-- V9.1 Bugfixes: Add DEFAULT NULL to nullable media/birthday RPCs so clearing values never fails with PostgREST PGRST202

-- 1. update_profile_birthday: allow clearing birthday via NULL or omitted p_birthday
CREATE OR REPLACE FUNCTION public.update_profile_birthday(
  p_birthday TIMESTAMPTZ DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_active_device_session(auth.uid()) THEN
    RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED';
  END IF;

  UPDATE public.profiles
  SET birthday = p_birthday, updated_at = now()
  WHERE id = auth.uid();
END;
$$;

REVOKE ALL ON FUNCTION public.update_profile_birthday(TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_profile_birthday(TIMESTAMPTZ) TO authenticated;

-- 2. update_memory_pin_media: allow detaching photo via NULL or omitted p_media_id
CREATE OR REPLACE FUNCTION public.update_memory_pin_media(
  p_pin_id UUID,
  p_media_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_pin public.memory_pins%ROWTYPE;
BEGIN
  SELECT * INTO v_pin FROM public.memory_pins WHERE id = p_pin_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_pin.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_MEMORY_PIN_ACCESS';
  END IF;

  UPDATE public.memory_pins
  SET media_id = p_media_id
  WHERE id = p_pin_id
  RETURNING * INTO v_pin;

  RETURN jsonb_build_object('id', v_pin.id, 'media_id', v_pin.media_id);
END;
$$;

REVOKE ALL ON FUNCTION public.update_memory_pin_media(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_memory_pin_media(UUID, UUID) TO authenticated;

-- 3. update_profile_avatar: allow clearing avatar via NULL or omitted p_media_id
CREATE OR REPLACE FUNCTION public.update_profile_avatar(
  p_media_id UUID DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_active_device_session(auth.uid()) THEN
    RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED';
  END IF;

  IF p_media_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.media
      WHERE id = p_media_id
        AND owner_id = auth.uid()
        AND is_one_time = false
        AND status IN ('reserved', 'ready')
    ) THEN
      RAISE EXCEPTION 'INVALID_AVATAR_MEDIA';
    END IF;

    UPDATE public.media
    SET status = 'ready'
    WHERE id = p_media_id
      AND owner_id = auth.uid()
      AND status = 'reserved';
  END IF;

  UPDATE public.profiles
  SET avatar_media_id = p_media_id, updated_at = now()
  WHERE id = auth.uid();
END;
$$;

REVOKE ALL ON FUNCTION public.update_profile_avatar(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_profile_avatar(UUID) TO authenticated;

-- 4. update_couple_cover: allow clearing couple cover via NULL or omitted p_media_id
CREATE OR REPLACE FUNCTION public.update_couple_cover(
  p_couple_id UUID,
  p_media_id UUID DEFAULT NULL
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
      WHERE id = p_media_id
        AND couple_id = p_couple_id
        AND is_one_time = false
        AND status IN ('reserved', 'ready')
    ) THEN
      RAISE EXCEPTION 'INVALID_COVER_MEDIA';
    END IF;

    UPDATE public.media
    SET status = 'ready'
    WHERE id = p_media_id
      AND couple_id = p_couple_id
      AND status = 'reserved';
  END IF;

  UPDATE public.couples
  SET cover_media_id = p_media_id, updated_at = now()
  WHERE id = p_couple_id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_couple_cover(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_couple_cover(UUID, UUID) TO authenticated;
