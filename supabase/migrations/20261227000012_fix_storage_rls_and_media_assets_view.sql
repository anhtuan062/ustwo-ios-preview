-- Fix Supabase Storage RLS for real Storage API uploads/downloads,
-- transition cover/avatar media rows from 'reserved' -> 'ready',
-- and add security_invoker compatibility view public.media_assets for existing IPA builds.

-- 1. Storage-safe authorization helpers (SECURITY DEFINER):
--    (a) Supabase Storage API (storage-api) sets auth.uid() via JWT claims but does NOT forward
--        PostgREST custom headers (x-ustwo-device-session) into current_setting('request.headers').
--        The reserve_media RPC already enforces x-ustwo-device-session before issuing storage_path.
--    (b) Running as SECURITY DEFINER safely checks public.media rows in status = 'reserved'
--        without being blocked by public.media's SELECT RLS (which restricts normal reads to status = 'ready').
CREATE OR REPLACE FUNCTION public.can_upload_storage_object(
  p_bucket_id TEXT,
  p_object_name TEXT
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT p_bucket_id = 'ustwo-media'
    AND auth.uid() IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM public.device_sessions ds
      WHERE ds.user_id = auth.uid()
        AND ds.is_active = true
        AND ds.revoked_at IS NULL
    )
    AND EXISTS (
      SELECT 1
      FROM public.media m
      JOIN public.couples c
        ON c.id = m.couple_id
       AND c.status = 'active'
      JOIN public.couple_members cm_self
        ON cm_self.couple_id = c.id
       AND cm_self.user_id = auth.uid()
       AND cm_self.confirmed_at IS NOT NULL
       AND cm_self.rejected_at IS NULL
      JOIN public.couple_members cm_other
        ON cm_other.couple_id = c.id
       AND cm_other.user_id <> auth.uid()
       AND cm_other.confirmed_at IS NOT NULL
       AND cm_other.rejected_at IS NULL
      WHERE (m.storage_path = LTRIM(p_object_name, '/') OR m.thumbnail_path = LTRIM(p_object_name, '/'))
        AND m.owner_id = auth.uid()
        AND m.status = 'reserved'
    );
$$;

REVOKE ALL ON FUNCTION public.can_upload_storage_object(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_upload_storage_object(TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.can_read_storage_object(
  p_bucket_id TEXT,
  p_object_name TEXT
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT p_bucket_id = 'ustwo-media'
    AND auth.uid() IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM public.device_sessions ds
      WHERE ds.user_id = auth.uid()
        AND ds.is_active = true
        AND ds.revoked_at IS NULL
    )
    AND EXISTS (
      SELECT 1
      FROM public.media m
      JOIN public.couples c
        ON c.id = m.couple_id
       AND c.status = 'active'
      JOIN public.couple_members cm_self
        ON cm_self.couple_id = c.id
       AND cm_self.user_id = auth.uid()
       AND cm_self.confirmed_at IS NOT NULL
       AND cm_self.rejected_at IS NULL
      JOIN public.couple_members cm_other
        ON cm_other.couple_id = c.id
       AND cm_other.user_id <> auth.uid()
       AND cm_other.confirmed_at IS NOT NULL
       AND cm_other.rejected_at IS NULL
      WHERE (m.storage_path = LTRIM(p_object_name, '/') OR m.thumbnail_path = LTRIM(p_object_name, '/'))
        AND (
          -- Owner can read own reserved (required by INSERT ... RETURNING during upload) and ready objects
          (m.owner_id = auth.uid() AND m.status IN ('reserved', 'ready'))
          -- Partner can ONLY read finalized, unlocked, non-one-time objects (AC08/AC09/AC12)
          OR (
            m.owner_id <> auth.uid()
            AND m.status = 'ready'
            AND (m.unlock_at IS NULL OR m.unlock_at <= now())
            AND m.is_one_time = false
          )
        )
    );
$$;

REVOKE ALL ON FUNCTION public.can_read_storage_object(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_read_storage_object(TEXT, TEXT) TO authenticated;

-- 2. Replace storage.objects RLS policies to use the storage-safe helpers
DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    DROP POLICY IF EXISTS ustwo_media_insert_reserved ON storage.objects;
    CREATE POLICY ustwo_media_insert_reserved ON storage.objects
      FOR INSERT TO authenticated
      WITH CHECK (
        public.can_upload_storage_object(bucket_id, name)
      );

    DROP POLICY IF EXISTS ustwo_media_select_authorized ON storage.objects;
    CREATE POLICY ustwo_media_select_authorized ON storage.objects
      FOR SELECT TO authenticated
      USING (
        public.can_read_storage_object(bucket_id, name)
      );
  END IF;
END $$;

-- 3. Finalize media status ('reserved' -> 'ready') when setting avatar or couple cover
CREATE OR REPLACE FUNCTION public.update_profile_avatar(
  p_media_id UUID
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

-- 4. Security-invoker compatibility view for already-installed iOS builds querying "media_assets"
--    Enforces 100% of public.media's RLS (media_select_active_member) on every query.
CREATE OR REPLACE VIEW public.media_assets
WITH (security_invoker = true) AS
SELECT
  id,
  couple_id,
  owner_id,
  pair_version,
  storage_path,
  thumbnail_path,
  media_kind,
  mime_type,
  byte_size,
  duration_seconds,
  width,
  height,
  status,
  is_one_time,
  one_time_viewed_at,
  one_time_viewed_by,
  unlock_at,
  created_at
FROM public.media;

REVOKE ALL ON public.media_assets FROM PUBLIC, anon;
GRANT SELECT ON public.media_assets TO authenticated;
