-- T01/T02/T03/T05: Conversation, Media (2-step reserve/finalize), Moments, Receipts, Reactions, Notification Outbox

CREATE TABLE IF NOT EXISTS public.media (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  owner_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  storage_path TEXT NOT NULL UNIQUE,
  thumbnail_path TEXT UNIQUE,
  media_kind TEXT NOT NULL CHECK (media_kind IN ('photo', 'video', 'voice', 'audio_photo', 'drawing', 'duo')),
  mime_type TEXT NOT NULL,
  byte_size BIGINT NOT NULL CHECK (byte_size > 0 AND byte_size <= 26214400),
  duration_seconds DOUBLE PRECISION CHECK (duration_seconds IS NULL OR (duration_seconds >= 0 AND duration_seconds <= 180)),
  width INTEGER CHECK (width IS NULL OR width > 0),
  height INTEGER CHECK (height IS NULL OR height > 0),
  status TEXT NOT NULL DEFAULT 'reserved' CHECK (status IN ('reserved', 'ready', 'recalled', 'deleted')),
  is_one_time BOOLEAN NOT NULL DEFAULT false,
  one_time_viewed_at TIMESTAMPTZ,
  one_time_viewed_by UUID REFERENCES public.profiles(id),
  unlock_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_media_couple_status ON public.media(couple_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_media_orphan_reaper ON public.media(status, created_at) WHERE status = 'reserved';

-- Moments: explicitly shared to album (and optionally widget if sender allows)
CREATE TABLE IF NOT EXISTS public.moments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  client_moment_id TEXT NOT NULL,
  media_id UUID NOT NULL REFERENCES public.media(id),
  caption TEXT CHECK (caption IS NULL OR char_length(caption) <= 300),
  allow_widget BOOLEAN NOT NULL DEFAULT false,
  recalled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (sender_id, client_moment_id),
  UNIQUE (media_id)
);

CREATE INDEX IF NOT EXISTS idx_moments_couple_created ON public.moments(couple_id, created_at DESC, id DESC);

-- Single 1-1 conversation messages with idempotent client_message_id & server sequence
CREATE TABLE IF NOT EXISTS public.messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  seq BIGINT GENERATED ALWAYS AS IDENTITY,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  client_message_id TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('text', 'moment', 'photo', 'video', 'voice', 'sticker', 'gif', 'touch', 'drawing', 'duo', 'letter_notice', 'system')),
  body TEXT CHECK (body IS NULL OR char_length(body) <= 4000),
  media_id UUID REFERENCES public.media(id),
  moment_id UUID REFERENCES public.moments(id),
  reply_to_message_id UUID REFERENCES public.messages(id),
  sticker_key TEXT,
  is_pinned BOOLEAN NOT NULL DEFAULT false,
  is_one_time BOOLEAN NOT NULL DEFAULT false,
  disappear_after_seconds INTEGER CHECK (disappear_after_seconds IS NULL OR disappear_after_seconds BETWEEN 10 AND 604800),
  expires_at TIMESTAMPTZ,
  scheduled_for TIMESTAMPTZ,
  delivered_at TIMESTAMPTZ,
  edited_at TIMESTAMPTZ,
  recalled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (sender_id, client_message_id)
);

CREATE INDEX IF NOT EXISTS idx_messages_couple_cursor ON public.messages(couple_id, created_at DESC, seq DESC);
CREATE INDEX IF NOT EXISTS idx_messages_scheduled ON public.messages(scheduled_for) WHERE scheduled_for IS NOT NULL AND delivered_at IS NULL AND recalled_at IS NULL;

CREATE TABLE IF NOT EXISTS public.message_receipts (
  message_id UUID NOT NULL REFERENCES public.messages(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  received_at TIMESTAMPTZ,
  read_at TIMESTAMPTZ,
  is_favorite BOOLEAN NOT NULL DEFAULT false,
  PRIMARY KEY (message_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.message_reactions (
  message_id UUID NOT NULL REFERENCES public.messages(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  emoji TEXT NOT NULL CHECK (char_length(emoji) BETWEEN 1 AND 16),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (message_id, user_id)
);

-- Transactional Notification Outbox (leased by Edge Function worker, never stores sensitive private body or GPS)
CREATE TABLE IF NOT EXISTS public.notification_outbox (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  recipient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  event_type TEXT NOT NULL CHECK (event_type IN ('message', 'moment', 'touch', 'miss_match', 'letter_due', 'duo_invite', 'place_event', 'game_turn', 'anniversary')),
  dedup_key TEXT NOT NULL,
  deep_link TEXT NOT NULL,
  discreet_title TEXT NOT NULL DEFAULT 'UsTwo',
  discreet_body TEXT NOT NULL DEFAULT 'Bạn có cập nhật mới',
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'leased', 'sent', 'cancelled', 'failed', 'expired')),
  attempt_count SMALLINT NOT NULL DEFAULT 0,
  leased_until TIMESTAMPTZ,
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (now() + interval '24 hours'),
  last_error TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (recipient_id, dedup_key)
);

CREATE INDEX IF NOT EXISTS idx_outbox_pending ON public.notification_outbox(status, expires_at, created_at) WHERE status IN ('pending', 'leased');

CREATE TABLE IF NOT EXISTS public.delivery_attempts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  outbox_id UUID NOT NULL REFERENCES public.notification_outbox(id) ON DELETE CASCADE,
  http_status INTEGER,
  apns_reason TEXT,
  attempted_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Enable RLS
ALTER TABLE public.media ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.moments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.message_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.message_reactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_outbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_attempts ENABLE ROW LEVEL SECURITY;

-- Media RLS: active couple member, blocks future-locked media (AC12) and recalled/deleted media
CREATE POLICY media_select_active_member ON public.media
  FOR SELECT TO authenticated
  USING (
    public.is_active_couple_member(couple_id)
    AND status = 'ready'
    AND (
      owner_id = auth.uid()
      OR (
        (unlock_at IS NULL OR unlock_at <= now())
        AND (is_one_time = false OR one_time_viewed_at IS NULL)
      )
    )
  );

-- Moments RLS: active couple member, hides recalled moments from partner
CREATE POLICY moments_select_active_member ON public.moments
  FOR SELECT TO authenticated
  USING (
    public.is_active_couple_member(couple_id)
    AND (recalled_at IS NULL OR sender_id = auth.uid())
  );

-- Messages RLS: hides future scheduled messages from recipient before scheduled_for (AC12) & expired disappearing messages
CREATE POLICY messages_select_active_member ON public.messages
  FOR SELECT TO authenticated
  USING (
    public.is_active_couple_member(couple_id)
    AND (
      sender_id = auth.uid()
      OR (
        (scheduled_for IS NULL OR scheduled_for <= now())
        AND (expires_at IS NULL OR expires_at > now())
      )
    )
  );

CREATE POLICY receipts_active_member ON public.message_receipts
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id) AND user_id = auth.uid());

CREATE POLICY reactions_active_member ON public.message_reactions
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id) AND user_id = auth.uid());

-- notification_outbox & delivery_attempts: server/service_role only (no authenticated policies)

-- ============================================================================
-- Media, Moment & Chat RPCs
-- ============================================================================

-- Step 1: Reserve media slot before uploading to private Storage bucket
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
  v_thumb := CASE WHEN p_media_kind IN ('photo', 'video', 'audio_photo', 'drawing', 'duo')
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

-- Step 2A: Finalize Moment (idempotent: 1 media -> 1 moment -> 1 chat message -> at most 1 notification outbox) (AC05/AC07)
CREATE OR REPLACE FUNCTION public.finalize_moment(
  p_couple_id UUID,
  p_client_moment_id TEXT,
  p_media_id UUID,
  p_caption TEXT DEFAULT NULL,
  p_allow_widget BOOLEAN DEFAULT false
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
  v_existing public.moments%ROWTYPE;
  v_media public.media%ROWTYPE;
  v_moment_id UUID;
  v_msg_id UUID;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  -- Idempotency check on retry after commit/lost response
  SELECT * INTO v_existing
  FROM public.moments
  WHERE sender_id = v_uid AND client_moment_id = p_client_moment_id;

  IF FOUND THEN
    SELECT id INTO v_msg_id FROM public.messages WHERE moment_id = v_existing.id LIMIT 1;
    RETURN jsonb_build_object(
      'moment_id', v_existing.id,
      'message_id', v_msg_id,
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
  VALUES (p_couple_id, v_uid, v_pv, p_client_moment_id, p_media_id, p_caption, COALESCE(p_allow_widget, false))
  RETURNING id INTO v_moment_id;

  INSERT INTO public.messages (couple_id, sender_id, pair_version, client_message_id, kind, body, media_id, moment_id)
  VALUES (p_couple_id, v_uid, v_pv, 'moment:' || p_client_moment_id, 'moment', p_caption, p_media_id, v_moment_id)
  RETURNING id INTO v_msg_id;

  INSERT INTO public.notification_outbox (couple_id, pair_version, recipient_id, event_type, dedup_key, deep_link, discreet_body)
  VALUES (p_couple_id, v_pv, v_partner_id, 'moment', 'moment:' || v_moment_id::text, 'ustwo://moment/' || v_moment_id::text, 'Có một khoảnh khắc mới')
  ON CONFLICT (recipient_id, dedup_key) DO NOTHING;

  RETURN jsonb_build_object(
    'moment_id', v_moment_id,
    'message_id', v_msg_id,
    'media_id', p_media_id,
    'idempotent_replay', false
  );
END;
$$;

-- Step 2B: Send chat message (chat-only photo NEVER creates a moment or widget entry!) (AC06/AC07)
CREATE OR REPLACE FUNCTION public.send_message(
  p_couple_id UUID,
  p_client_message_id TEXT,
  p_kind TEXT,
  p_body TEXT DEFAULT NULL,
  p_media_id UUID DEFAULT NULL,
  p_reply_to_message_id UUID DEFAULT NULL,
  p_sticker_key TEXT DEFAULT NULL,
  p_is_one_time BOOLEAN DEFAULT false,
  p_disappear_after_seconds INTEGER DEFAULT NULL,
  p_scheduled_for TIMESTAMPTZ DEFAULT NULL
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
  v_existing public.messages%ROWTYPE;
  v_msg public.messages%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  SELECT * INTO v_existing
  FROM public.messages
  WHERE sender_id = v_uid AND client_message_id = p_client_message_id;

  IF FOUND THEN
    RETURN jsonb_build_object('message_id', v_existing.id, 'seq', v_existing.seq, 'created_at', v_existing.created_at, 'idempotent_replay', true);
  END IF;

  v_pv := public.active_pair_version(p_couple_id);
  v_partner_id := public.active_partner_id(p_couple_id);

  IF p_media_id IS NOT NULL THEN
    UPDATE public.media
    SET status = 'ready',
        is_one_time = COALESCE(p_is_one_time, is_one_time),
        unlock_at = COALESCE(p_scheduled_for, unlock_at)
    WHERE id = p_media_id AND couple_id = p_couple_id AND owner_id = v_uid AND status IN ('reserved', 'ready');
    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVALID_MEDIA_RESERVATION';
    END IF;
  END IF;

  INSERT INTO public.messages (
    couple_id, sender_id, pair_version, client_message_id, kind, body, media_id,
    reply_to_message_id, sticker_key, is_one_time, disappear_after_seconds,
    expires_at, scheduled_for, delivered_at
  )
  VALUES (
    p_couple_id, v_uid, v_pv, p_client_message_id, p_kind, p_body, p_media_id,
    p_reply_to_message_id, p_sticker_key, COALESCE(p_is_one_time, false), p_disappear_after_seconds,
    CASE WHEN p_disappear_after_seconds IS NOT NULL AND p_scheduled_for IS NULL THEN now() + make_interval(secs => p_disappear_after_seconds) ELSE NULL END,
    p_scheduled_for,
    CASE WHEN p_scheduled_for IS NULL THEN now() ELSE NULL END
  )
  RETURNING * INTO v_msg;

  -- Only enqueue immediate notification if not scheduled for the future (AC12)
  IF p_scheduled_for IS NULL OR p_scheduled_for <= now() THEN
    INSERT INTO public.notification_outbox (couple_id, pair_version, recipient_id, event_type, dedup_key, deep_link, discreet_body)
    VALUES (p_couple_id, v_pv, v_partner_id, 'message', 'msg:' || v_msg.id::text, 'ustwo://chat?messageId=' || v_msg.id::text, 'Bạn có tin nhắn mới')
    ON CONFLICT (recipient_id, dedup_key) DO NOTHING;
  END IF;

  RETURN jsonb_build_object('message_id', v_msg.id, 'seq', v_msg.seq, 'created_at', v_msg.created_at, 'idempotent_replay', false);
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_received(p_message_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_msg public.messages%ROWTYPE;
BEGIN
  SELECT * INTO v_msg FROM public.messages WHERE id = p_message_id;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_msg.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_MESSAGE_ACCESS';
  END IF;

  INSERT INTO public.message_receipts (message_id, user_id, couple_id, received_at)
  VALUES (p_message_id, v_uid, v_msg.couple_id, now())
  ON CONFLICT (message_id, user_id) DO UPDATE
  SET received_at = COALESCE(public.message_receipts.received_at, now());

  RETURN jsonb_build_object('message_id', p_message_id, 'received', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_read(p_message_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_msg public.messages%ROWTYPE;
  v_allow BOOLEAN := true;
BEGIN
  SELECT * INTO v_msg FROM public.messages WHERE id = p_message_id;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_msg.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_MESSAGE_ACCESS';
  END IF;

  SELECT COALESCE(share_read_receipts, true) INTO v_allow
  FROM public.sharing_settings WHERE user_id = v_uid;

  INSERT INTO public.message_receipts (message_id, user_id, couple_id, received_at, read_at)
  VALUES (p_message_id, v_uid, v_msg.couple_id, now(), CASE WHEN v_allow THEN now() ELSE NULL END)
  ON CONFLICT (message_id, user_id) DO UPDATE
  SET received_at = COALESCE(public.message_receipts.received_at, now()),
      read_at = CASE WHEN v_allow THEN COALESCE(public.message_receipts.read_at, now()) ELSE public.message_receipts.read_at END;

  RETURN jsonb_build_object('message_id', p_message_id, 'read_recorded', v_allow);
END;
$$;

-- Recall message (and linked moment/media tombstones) (AC08)
CREATE OR REPLACE FUNCTION public.recall_message(p_message_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_msg public.messages%ROWTYPE;
BEGIN
  SELECT * INTO v_msg FROM public.messages WHERE id = p_message_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_msg.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_MESSAGE_ACCESS';
  END IF;
  IF v_msg.sender_id <> v_uid THEN
    RAISE EXCEPTION 'ONLY_SENDER_CAN_RECALL';
  END IF;

  UPDATE public.messages
  SET recalled_at = now(),
      body = NULL,
      sticker_key = NULL
  WHERE id = p_message_id;

  IF v_msg.moment_id IS NOT NULL THEN
    UPDATE public.moments
    SET recalled_at = now(), caption = NULL, allow_widget = false
    WHERE id = v_msg.moment_id;
  END IF;

  IF v_msg.media_id IS NOT NULL THEN
    UPDATE public.media
    SET status = 'recalled'
    WHERE id = v_msg.media_id;
  END IF;

  RETURN jsonb_build_object('message_id', p_message_id, 'recalled', true, 'moment_id', v_msg.moment_id, 'media_id', v_msg.media_id);
END;
$$;

-- Atomic one-time media view grant (can only be consumed ONCE by recipient)
CREATE OR REPLACE FUNCTION public.consume_one_time_media(p_media_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_media public.media%ROWTYPE;
BEGIN
  SELECT * INTO v_media FROM public.media WHERE id = p_media_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_media.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_MEDIA_ACCESS';
  END IF;
  IF v_media.status <> 'ready' THEN
    RAISE EXCEPTION 'MEDIA_NOT_AVAILABLE';
  END IF;
  IF v_media.unlock_at IS NOT NULL AND now() < v_media.unlock_at THEN
    RAISE EXCEPTION 'MEDIA_LOCKED_UNTIL_SCHEDULE';
  END IF;
  IF NOT v_media.is_one_time THEN
    RETURN jsonb_build_object('granted', true, 'storage_path', v_media.storage_path, 'one_time', false);
  END IF;
  IF v_media.owner_id = v_uid THEN
    RETURN jsonb_build_object('granted', true, 'storage_path', v_media.storage_path, 'one_time', true, 'owner', true);
  END IF;
  IF v_media.one_time_viewed_at IS NOT NULL THEN
    RETURN jsonb_build_object('granted', false, 'reason', 'ALREADY_CONSUMED');
  END IF;

  UPDATE public.media
  SET one_time_viewed_at = now(), one_time_viewed_by = v_uid
  WHERE id = p_media_id;

  RETURN jsonb_build_object('granted', true, 'storage_path', v_media.storage_path, 'one_time', true);
END;
$$;

REVOKE ALL ON FUNCTION public.reserve_media(UUID, TEXT, TEXT, BIGINT, DOUBLE PRECISION, INTEGER, INTEGER, BOOLEAN, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reserve_media(UUID, TEXT, TEXT, BIGINT, DOUBLE PRECISION, INTEGER, INTEGER, BOOLEAN, TIMESTAMPTZ) TO authenticated;

REVOKE ALL ON FUNCTION public.finalize_moment(UUID, TEXT, UUID, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.finalize_moment(UUID, TEXT, UUID, TEXT, BOOLEAN) TO authenticated;

REVOKE ALL ON FUNCTION public.send_message(UUID, TEXT, TEXT, TEXT, UUID, UUID, TEXT, BOOLEAN, INTEGER, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_message(UUID, TEXT, TEXT, TEXT, UUID, UUID, TEXT, BOOLEAN, INTEGER, TIMESTAMPTZ) TO authenticated;

REVOKE ALL ON FUNCTION public.mark_received(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_received(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.mark_read(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_read(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.recall_message(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.recall_message(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.consume_one_time_media(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consume_one_time_media(UUID) TO authenticated;
