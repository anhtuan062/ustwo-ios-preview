-- T06 (V1.1): Quick Interactions (Miss, Hug, Kiss, etc.), 30s Mutual Miss Matching, Shared Drawing Strokes, Nudges

CREATE TABLE IF NOT EXISTS public.touch_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  client_event_id TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('miss', 'hug', 'kiss', 'heart', 'poke', 'pat', 'makeup', 'date_invite', 'cheer', 'goodnight', 'goodmorning')),
  note TEXT CHECK (note IS NULL OR char_length(note) <= 200),
  matched_with_id UUID REFERENCES public.touch_events(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (sender_id, client_event_id)
);

CREATE INDEX IF NOT EXISTS idx_touch_events_couple_kind_time
  ON public.touch_events(couple_id, kind, created_at DESC);

CREATE TABLE IF NOT EXISTS public.miss_matches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  touch_a_id UUID NOT NULL UNIQUE REFERENCES public.touch_events(id) ON DELETE CASCADE,
  touch_b_id UUID NOT NULL UNIQUE REFERENCES public.touch_events(id) ON DELETE CASCADE,
  matched_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.drawing_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL DEFAULT 'Bảng vẽ chung' CHECK (char_length(trim(title)) BETWEEN 1 AND 80),
  saved_media_id UUID REFERENCES public.media(id),
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.drawing_strokes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  seq BIGINT GENERATED ALWAYS AS IDENTITY,
  session_id UUID NOT NULL REFERENCES public.drawing_sessions(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  author_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  client_stroke_id TEXT NOT NULL,
  color_hex TEXT NOT NULL CHECK (color_hex ~ '^#[0-9A-Fa-f]{6}$'),
  line_width DOUBLE PRECISION NOT NULL CHECK (line_width BETWEEN 0.5 AND 30),
  -- Normalized coordinates [{x: 0..1, y: 0..1}, ...]
  points JSONB NOT NULL CHECK (jsonb_typeof(points) = 'array' AND jsonb_array_length(points) BETWEEN 1 AND 500),
  undone_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (author_id, client_stroke_id)
);

CREATE INDEX IF NOT EXISTS idx_drawing_strokes_session_seq
  ON public.drawing_strokes(session_id, seq ASC);

CREATE TABLE IF NOT EXISTS public.scheduled_nudges (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  owner_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('goodnight', 'goodmorning')),
  local_time TIME NOT NULL,
  timezone TEXT NOT NULL DEFAULT 'Asia/Ho_Chi_Minh',
  message_text TEXT NOT NULL CHECK (char_length(trim(message_text)) BETWEEN 1 AND 160),
  is_enabled BOOLEAN NOT NULL DEFAULT true,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (owner_id, kind)
);

ALTER TABLE public.touch_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.miss_matches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.drawing_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.drawing_strokes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scheduled_nudges ENABLE ROW LEVEL SECURITY;

CREATE POLICY touch_events_member_select ON public.touch_events
  FOR SELECT TO authenticated
  USING (public.is_active_couple_member(couple_id));

CREATE POLICY miss_matches_member_select ON public.miss_matches
  FOR SELECT TO authenticated
  USING (public.is_active_couple_member(couple_id));

CREATE POLICY drawing_sessions_member_all ON public.drawing_sessions
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id) AND created_by = auth.uid());

CREATE POLICY drawing_strokes_member_select ON public.drawing_strokes
  FOR SELECT TO authenticated
  USING (public.is_active_couple_member(couple_id));

CREATE POLICY scheduled_nudges_owner_all ON public.scheduled_nudges
  FOR ALL TO authenticated
  USING (owner_id = auth.uid() AND public.is_active_couple_member(couple_id))
  WITH CHECK (owner_id = auth.uid() AND public.is_active_couple_member(couple_id));

-- Send quick touch with rate-limiting, idempotency, coalesced notification, and atomic 30s "Cùng nhớ nhau" match (AC14)
CREATE OR REPLACE FUNCTION public.send_touch(
  p_couple_id UUID,
  p_client_event_id TEXT,
  p_kind TEXT,
  p_note TEXT DEFAULT NULL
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
  v_existing public.touch_events%ROWTYPE;
  v_touch public.touch_events%ROWTYPE;
  v_partner_miss public.touch_events%ROWTYPE;
  v_match_id UUID;
  v_recent_count INTEGER;
  v_bucket TEXT;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  -- Idempotency on reconnect/retry (AC14)
  SELECT * INTO v_existing
  FROM public.touch_events
  WHERE sender_id = v_uid AND client_event_id = p_client_event_id;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'touch_id', v_existing.id,
      'matched', v_existing.matched_with_id IS NOT NULL,
      'idempotent_replay', true
    );
  END IF;

  -- Rate limit: max 6 rapid touches per minute per sender to prevent spam
  SELECT COUNT(*) INTO v_recent_count
  FROM public.touch_events
  WHERE sender_id = v_uid AND couple_id = p_couple_id AND created_at > now() - interval '60 seconds';
  IF v_recent_count >= 6 THEN
    RAISE EXCEPTION 'TOUCH_RATE_LIMITED';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);
  v_partner_id := public.active_partner_id(p_couple_id);

  INSERT INTO public.touch_events (couple_id, sender_id, pair_version, client_event_id, kind, note)
  VALUES (p_couple_id, v_uid, v_pv, p_client_event_id, p_kind, p_note)
  RETURNING * INTO v_touch;

  -- 30-second server-clock mutual Miss match (each miss matched at most once!)
  IF p_kind = 'miss' THEN
    SELECT * INTO v_partner_miss
    FROM public.touch_events
    WHERE couple_id = p_couple_id
      AND sender_id = v_partner_id
      AND kind = 'miss'
      AND matched_with_id IS NULL
      AND created_at >= v_touch.created_at - interval '30 seconds'
      AND created_at <= v_touch.created_at
    ORDER BY created_at ASC
    LIMIT 1
    FOR UPDATE SKIP LOCKED;

    IF FOUND THEN
      UPDATE public.touch_events SET matched_with_id = v_touch.id WHERE id = v_partner_miss.id;
      UPDATE public.touch_events SET matched_with_id = v_partner_miss.id WHERE id = v_touch.id;

      INSERT INTO public.miss_matches (couple_id, touch_a_id, touch_b_id)
      VALUES (p_couple_id, LEAST(v_partner_miss.id, v_touch.id), GREATEST(v_partner_miss.id, v_touch.id))
      RETURNING id INTO v_match_id;

      INSERT INTO public.notification_outbox (couple_id, pair_version, recipient_id, event_type, dedup_key, deep_link, discreet_body)
      VALUES (p_couple_id, v_pv, v_partner_id, 'miss_match', 'miss_match:' || v_match_id::text, 'ustwo://touch/miss', 'Hai bạn vừa cùng nhớ nhau!')
      ON CONFLICT (recipient_id, dedup_key) DO NOTHING;

      RETURN jsonb_build_object('touch_id', v_touch.id, 'matched', true, 'match_id', v_match_id, 'idempotent_replay', false);
    END IF;
  END IF;

  -- Coalesce notifications within 2-minute window by kind so rapid taps never spam push (AC14)
  v_bucket := to_char(date_trunc('minute', now()), 'YYYYMMDDHH24MI');
  INSERT INTO public.notification_outbox (couple_id, pair_version, recipient_id, event_type, dedup_key, deep_link, discreet_body)
  VALUES (p_couple_id, v_pv, v_partner_id, 'touch', 'touch:' || p_kind || ':' || left(v_bucket, 11), 'ustwo://touch/' || p_kind, 'Người ấy vừa gửi một tương tác nhỏ')
  ON CONFLICT (recipient_id, dedup_key) DO NOTHING;

  RETURN jsonb_build_object('touch_id', v_touch.id, 'matched', false, 'idempotent_replay', false);
END;
$$;

-- Submit drawing stroke (idempotent on reconnect, AC15)
CREATE OR REPLACE FUNCTION public.submit_stroke(
  p_session_id UUID,
  p_client_stroke_id TEXT,
  p_color_hex TEXT,
  p_line_width DOUBLE PRECISION,
  p_points JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_session public.drawing_sessions%ROWTYPE;
  v_existing public.drawing_strokes%ROWTYPE;
  v_stroke public.drawing_strokes%ROWTYPE;
BEGIN
  SELECT * INTO v_session FROM public.drawing_sessions WHERE id = p_session_id;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_session.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_DRAWING_ACCESS';
  END IF;

  SELECT * INTO v_existing FROM public.drawing_strokes WHERE author_id = v_uid AND client_stroke_id = p_client_stroke_id;
  IF FOUND THEN
    RETURN jsonb_build_object('stroke_id', v_existing.id, 'seq', v_existing.seq, 'idempotent_replay', true);
  END IF;

  INSERT INTO public.drawing_strokes (session_id, couple_id, author_id, client_stroke_id, color_hex, line_width, points)
  VALUES (p_session_id, v_session.couple_id, v_uid, p_client_stroke_id, p_color_hex, p_line_width, p_points)
  RETURNING * INTO v_stroke;

  UPDATE public.drawing_sessions SET updated_at = now() WHERE id = p_session_id;

  RETURN jsonb_build_object('stroke_id', v_stroke.id, 'seq', v_stroke.seq, 'idempotent_replay', false);
END;
$$;

-- Undo own stroke only
CREATE OR REPLACE FUNCTION public.undo_stroke(p_stroke_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_stroke public.drawing_strokes%ROWTYPE;
BEGIN
  SELECT * INTO v_stroke FROM public.drawing_strokes WHERE id = p_stroke_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_stroke.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_DRAWING_ACCESS';
  END IF;
  IF v_stroke.author_id <> v_uid THEN
    RAISE EXCEPTION 'ONLY_AUTHOR_CAN_UNDO_STROKE';
  END IF;

  UPDATE public.drawing_strokes SET undone_at = COALESCE(undone_at, now()) WHERE id = p_stroke_id;
  RETURN jsonb_build_object('stroke_id', p_stroke_id, 'undone', true);
END;
$$;

REVOKE ALL ON FUNCTION public.send_touch(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_touch(UUID, TEXT, TEXT, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.submit_stroke(UUID, TEXT, TEXT, DOUBLE PRECISION, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_stroke(UUID, TEXT, TEXT, DOUBLE PRECISION, JSONB) TO authenticated;

REVOKE ALL ON FUNCTION public.undo_stroke(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.undo_stroke(UUID) TO authenticated;
