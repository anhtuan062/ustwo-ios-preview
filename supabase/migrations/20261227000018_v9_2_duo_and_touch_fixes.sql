-- V9.2 Bugfixes:
-- 1. Add seat1_author_id & seat2_author_id to duo_sessions and return full seat fields from submit_duo_photo
-- 2. Allow 'note' kind in touch_events CHECK constraint so QuickInteractionsView "Lời nhắn" succeeds

-- 1. Duo Photo author tracking
ALTER TABLE public.duo_sessions
  ADD COLUMN IF NOT EXISTS seat1_author_id UUID REFERENCES public.profiles(id),
  ADD COLUMN IF NOT EXISTS seat2_author_id UUID REFERENCES public.profiles(id);

-- Backfill existing media rows where possible
UPDATE public.duo_sessions ds
SET seat1_author_id = m.owner_id
FROM public.media m
WHERE ds.seat1_media_id = m.id
  AND ds.seat1_author_id IS NULL;

UPDATE public.duo_sessions ds
SET seat2_author_id = m.owner_id
FROM public.media m
WHERE ds.seat2_media_id = m.id
  AND ds.seat2_author_id IS NULL;

CREATE OR REPLACE FUNCTION public.submit_duo_photo(
  p_session_id UUID,
  p_media_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_session public.duo_sessions%ROWTYPE;
  v_seat SMALLINT;
BEGIN
  SELECT * INTO v_session FROM public.duo_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_session.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_DUO_ACCESS';
  END IF;

  IF v_session.status IN ('declined', 'cancelled', 'expired') OR now() > v_session.expires_at THEN
    UPDATE public.duo_sessions SET status = 'expired', updated_at = now() WHERE id = p_session_id AND status IN ('invited', 'accepted');
    RAISE EXCEPTION 'DUO_SESSION_EXPIRED';
  END IF;

  SELECT seat INTO v_seat FROM public.couple_members WHERE couple_id = v_session.couple_id AND user_id = v_uid;

  UPDATE public.media SET status = 'ready' WHERE id = p_media_id AND owner_id = v_uid AND couple_id = v_session.couple_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_MEDIA_OWNER';
  END IF;

  IF v_seat = 1 THEN
    UPDATE public.duo_sessions
    SET seat1_media_id = p_media_id,
        seat1_author_id = v_uid,
        status = 'accepted',
        updated_at = now()
    WHERE id = p_session_id
    RETURNING * INTO v_session;
  ELSE
    UPDATE public.duo_sessions
    SET seat2_media_id = p_media_id,
        seat2_author_id = v_uid,
        status = 'accepted',
        updated_at = now()
    WHERE id = p_session_id
    RETURNING * INTO v_session;
  END IF;

  IF v_session.seat1_media_id IS NOT NULL AND v_session.seat2_media_id IS NOT NULL THEN
    UPDATE public.duo_sessions
    SET status = 'completed', updated_at = now()
    WHERE id = p_session_id
    RETURNING * INTO v_session;
  END IF;

  RETURN jsonb_build_object(
    'session_id', v_session.id,
    'initiator_id', v_session.initiator_id,
    'prompt_text', v_session.prompt_text,
    'status', v_session.status,
    'seat1_author_id', v_session.seat1_author_id,
    'seat1_media_id', v_session.seat1_media_id,
    'seat2_author_id', v_session.seat2_author_id,
    'seat2_media_id', v_session.seat2_media_id,
    'expires_at', v_session.expires_at,
    'ready_to_compose', (v_session.seat1_media_id IS NOT NULL AND v_session.seat2_media_id IS NOT NULL)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_duo_photo(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_duo_photo(UUID, UUID) TO authenticated;

-- 2. Allow 'note' kind in public.touch_events
DO $$
DECLARE
  v_conname TEXT;
BEGIN
  FOR v_conname IN
    SELECT c.conname
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'touch_events'
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) LIKE '%kind%'
  LOOP
    EXECUTE format('ALTER TABLE public.touch_events DROP CONSTRAINT %I', v_conname);
  END LOOP;

  ALTER TABLE public.touch_events
    ADD CONSTRAINT touch_events_kind_check
    CHECK (kind IN ('miss', 'hug', 'kiss', 'heart', 'poke', 'pat', 'makeup', 'date_invite', 'cheer', 'goodnight', 'goodmorning', 'note'));
END $$;

-- 3. Auto-finalize reserved media attached to memory_pins or journal_entries so partner can view & reaper never deletes it
CREATE OR REPLACE FUNCTION public.finalize_attached_media_on_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.media_id IS NOT NULL THEN
    UPDATE public.media
    SET status = 'ready'
    WHERE id = NEW.media_id
      AND couple_id = NEW.couple_id
      AND is_one_time = false
      AND status = 'reserved';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.finalize_attached_media_on_write() FROM PUBLIC, anon;

DROP TRIGGER IF EXISTS trg_finalize_memory_pin_media ON public.memory_pins;
CREATE TRIGGER trg_finalize_memory_pin_media
  BEFORE INSERT OR UPDATE OF media_id ON public.memory_pins
  FOR EACH ROW EXECUTE FUNCTION public.finalize_attached_media_on_write();

DROP TRIGGER IF EXISTS trg_finalize_journal_media ON public.journal_entries;
CREATE TRIGGER trg_finalize_journal_media
  BEFORE INSERT OR UPDATE OF media_id ON public.journal_entries
  FOR EACH ROW EXECUTE FUNCTION public.finalize_attached_media_on_write();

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

  IF p_media_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.media
      WHERE id = p_media_id
        AND couple_id = v_pin.couple_id
        AND is_one_time = false
        AND status IN ('reserved', 'ready')
    ) THEN
      RAISE EXCEPTION 'INVALID_MEMORY_PIN_MEDIA';
    END IF;

    UPDATE public.media
    SET status = 'ready'
    WHERE id = p_media_id
      AND couple_id = v_pin.couple_id
      AND status = 'reserved';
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

-- 4. Support persisting notify_preview in update_sharing RPC (replaces 9-arg overload cleanly)
DROP FUNCTION IF EXISTS public.update_sharing(UUID, TEXT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN);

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

REVOKE ALL ON FUNCTION public.update_sharing(UUID, TEXT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_sharing(UUID, TEXT, TEXT, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN) TO authenticated;
