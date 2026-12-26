-- V7 User Feedback Updates:
-- 1. Convert profiles.birthday to TIMESTAMPTZ & add update_profile_birthday RPC (syncs into Calendar)
-- 2. Add SECURITY DEFINER toggle_pin_message RPC (fixes Chat message pinning blocked by messages UPDATE RLS)
-- 3. Add public.moment_reactions table + RLS + react_to_moment RPC (direct Home heart/emoji reactions)
-- 4. Update finalize_moment so Capture posts ONLY to Moments/Album/Widget (no longer auto-injects into Chat)

-- 1. Profile birthday -> TIMESTAMPTZ + RPC
ALTER TABLE public.profiles
  ALTER COLUMN birthday TYPE TIMESTAMPTZ
  USING CASE
    WHEN birthday IS NULL THEN NULL
    ELSE (birthday::timestamp AT TIME ZONE 'UTC')
  END;

CREATE OR REPLACE FUNCTION public.update_profile_birthday(
  p_birthday TIMESTAMPTZ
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

-- 2. Authorized Chat Pin Toggle RPC (public.messages intentionally blocks direct client UPDATE via RLS)
CREATE OR REPLACE FUNCTION public.toggle_pin_message(
  p_message_id UUID,
  p_is_pinned BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_msg public.messages%ROWTYPE;
BEGIN
  SELECT * INTO v_msg FROM public.messages WHERE id = p_message_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'MESSAGE_NOT_FOUND';
  END IF;
  IF NOT public.is_active_couple_member(v_msg.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  UPDATE public.messages
  SET is_pinned = COALESCE(p_is_pinned, false)
  WHERE id = p_message_id;
END;
$$;

REVOKE ALL ON FUNCTION public.toggle_pin_message(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.toggle_pin_message(UUID, BOOLEAN) TO authenticated;

-- 3. Direct Home Moment Reactions (works independently of Chat messages)
CREATE TABLE IF NOT EXISTS public.moment_reactions (
  moment_id UUID NOT NULL REFERENCES public.moments(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  emoji TEXT NOT NULL CHECK (char_length(emoji) BETWEEN 1 AND 16),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (moment_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_moment_reactions_couple ON public.moment_reactions(couple_id, moment_id);

ALTER TABLE public.moment_reactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS moment_reactions_active_member ON public.moment_reactions;
CREATE POLICY moment_reactions_active_member ON public.moment_reactions
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id) AND user_id = auth.uid());

CREATE OR REPLACE FUNCTION public.react_to_moment(
  p_couple_id UUID,
  p_moment_id UUID,
  p_emoji TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.moments
    WHERE id = p_moment_id AND couple_id = p_couple_id AND recalled_at IS NULL
  ) THEN
    RAISE EXCEPTION 'MOMENT_NOT_FOUND';
  END IF;

  INSERT INTO public.moment_reactions (moment_id, user_id, couple_id, emoji, created_at)
  VALUES (p_moment_id, v_uid, p_couple_id, p_emoji, now())
  ON CONFLICT (moment_id, user_id) DO UPDATE
    SET emoji = EXCLUDED.emoji, created_at = now();
END;
$$;

REVOKE ALL ON FUNCTION public.react_to_moment(UUID, UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.react_to_moment(UUID, UUID, TEXT) TO authenticated;

-- 4. Capture goes ONLY to Moments (Home + Album + Widget), NOT auto-duplicated into Chat
CREATE OR REPLACE FUNCTION public.finalize_moment(
  p_couple_id UUID,
  p_client_moment_id TEXT,
  p_media_id UUID,
  p_caption TEXT DEFAULT NULL,
  p_allow_widget BOOLEAN DEFAULT true
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_pv INTEGER;
  v_partner_id UUID;
  v_media public.media%ROWTYPE;
  v_existing public.moments%ROWTYPE;
  v_moment_id UUID;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  SELECT * INTO v_existing
  FROM public.moments
  WHERE sender_id = v_uid AND client_moment_id = p_client_moment_id;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'moment_id', v_existing.id,
      'message_id', NULL,
      'media_id', v_existing.media_id,
      'idempotent_replay', true
    );
  END IF;

  SELECT * INTO v_media
  FROM public.media
  WHERE id = p_media_id AND couple_id = p_couple_id AND owner_id = v_uid
  FOR UPDATE;

  IF NOT FOUND OR v_media.status NOT IN ('reserved', 'ready') THEN
    RAISE EXCEPTION 'INVALID_MEDIA_RESERVATION';
  END IF;
  IF v_media.is_one_time THEN
    RAISE EXCEPTION 'ONE_TIME_MEDIA_CANNOT_BE_MOMENT';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);
  v_partner_id := public.active_partner_id(p_couple_id);

  UPDATE public.media SET status = 'ready' WHERE id = p_media_id;

  INSERT INTO public.moments (couple_id, sender_id, pair_version, client_moment_id, media_id, caption, allow_widget)
  VALUES (p_couple_id, v_uid, v_pv, p_client_moment_id, p_media_id, p_caption, COALESCE(p_allow_widget, true))
  RETURNING id INTO v_moment_id;

  INSERT INTO public.notification_outbox (couple_id, pair_version, recipient_id, event_type, dedup_key, deep_link, discreet_body)
  VALUES (p_couple_id, v_pv, v_partner_id, 'moment', 'moment:' || v_moment_id::text, 'ustwo://moment/' || v_moment_id::text, 'Có một khoảnh khắc mới')
  ON CONFLICT (recipient_id, dedup_key) DO NOTHING;

  RETURN jsonb_build_object(
    'moment_id', v_moment_id,
    'message_id', NULL,
    'media_id', p_media_id,
    'idempotent_replay', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.finalize_moment(UUID, TEXT, UUID, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.finalize_moment(UUID, TEXT, UUID, TEXT, BOOLEAN) TO authenticated;
