-- T01/T10: Private Storage Bucket Policies, Orphan Media Reaper, Outbox Leasing, and Strict Permission Hardening

-- Ensure private bucket exists when storage schema is present (Supabase runtime)
DO $$
BEGIN
  IF to_regclass('storage.buckets') IS NOT NULL THEN
    INSERT INTO storage.buckets (id, name, public, file_size_limit)
    VALUES ('ustwo-media', 'ustwo-media', false, 26214400)
    ON CONFLICT (id) DO UPDATE SET public = false, file_size_limit = 26214400;
  END IF;
END $$;

-- Storage object RLS policies (only applied when storage.objects exists)
DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    DROP POLICY IF EXISTS ustwo_media_insert_reserved ON storage.objects;
    CREATE POLICY ustwo_media_insert_reserved ON storage.objects
      FOR INSERT TO authenticated
      WITH CHECK (
        bucket_id = 'ustwo-media'
        AND EXISTS (
          SELECT 1
          FROM public.media m
          WHERE (m.storage_path = name OR m.thumbnail_path = name)
            AND m.owner_id = auth.uid()
            AND m.status = 'reserved'
            AND public.is_active_couple_member(m.couple_id)
        )
      );

    -- Direct object SELECT honors exact same rules as public.media (blocks future-locked, one-time, recalled, and unconfirmed pairs!)
    DROP POLICY IF EXISTS ustwo_media_select_authorized ON storage.objects;
    CREATE POLICY ustwo_media_select_authorized ON storage.objects
      FOR SELECT TO authenticated
      USING (
        bucket_id = 'ustwo-media'
        AND EXISTS (
          SELECT 1
          FROM public.media m
          WHERE (m.storage_path = name OR m.thumbnail_path = name)
            AND m.status = 'ready'
            AND public.is_active_couple_member(m.couple_id)
            AND (
              m.owner_id = auth.uid()
              OR (
                (m.unlock_at IS NULL OR m.unlock_at <= now())
                AND m.is_one_time = false
              )
            )
        )
      );
  END IF;
END $$;

-- Lease pending notifications for Edge Function worker (prevents duplicate dispatch)
CREATE OR REPLACE FUNCTION public.lease_notification_outbox(p_limit INTEGER DEFAULT 25, p_lease_seconds INTEGER DEFAULT 60)
RETURNS SETOF public.notification_outbox
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  -- Expire old entries first
  UPDATE public.notification_outbox
  SET status = 'expired', updated_at = now()
  WHERE status IN ('pending', 'leased') AND expires_at <= now();

  RETURN QUERY
  WITH picked AS (
    SELECT id
    FROM public.notification_outbox
    WHERE (status = 'pending' OR (status = 'leased' AND leased_until < now()))
      AND expires_at > now()
      AND attempt_count < 5
    ORDER BY created_at ASC
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  )
  UPDATE public.notification_outbox o
  SET status = 'leased',
      leased_until = now() + make_interval(secs => p_lease_seconds),
      attempt_count = o.attempt_count + 1,
      updated_at = now()
  FROM picked
  WHERE o.id = picked.id
  RETURNING o.*;
END;
$$;

-- Reap orphaned reserved media older than 30 minutes (returns storage paths for Edge Function to delete via Storage API)
CREATE OR REPLACE FUNCTION public.reap_orphan_media(p_older_than_minutes INTEGER DEFAULT 30)
RETURNS TABLE(media_id UUID, storage_path TEXT, thumbnail_path TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  RETURN QUERY
  UPDATE public.media
  SET status = 'deleted'
  WHERE status = 'reserved'
    AND created_at < now() - make_interval(mins => p_older_than_minutes)
  RETURNING id, public.media.storage_path, public.media.thumbnail_path;
END;
$$;

-- Strictly revoke direct write access on server-controlled tables from anon and authenticated where RPCs must be used
REVOKE ALL ON public.notification_outbox FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.delivery_attempts FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.scheduled_deliveries FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.latest_locations FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE ON public.latest_locations FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.location_grants FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.coin_wallets FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.coin_ledger FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.room_inventory FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.daily_answers FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.game_moves FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.device_sessions FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.couple_members FROM authenticated;

REVOKE ALL ON FUNCTION public.lease_notification_outbox(INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.lease_notification_outbox(INTEGER, INTEGER) TO service_role;

REVOKE ALL ON FUNCTION public.reap_orphan_media(INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reap_orphan_media(INTEGER) TO service_role;
