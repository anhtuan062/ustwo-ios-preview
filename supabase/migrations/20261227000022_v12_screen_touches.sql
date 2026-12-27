-- V12 Screen Touches: Contextual discreet notifications per touch kind + accurate today_miss_count return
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
  v_pv INTEGER;
  v_partner_id UUID;
  v_tz TEXT := 'Asia/Ho_Chi_Minh';
  v_existing public.touch_events%ROWTYPE;
  v_touch public.touch_events%ROWTYPE;
  v_partner_miss public.touch_events%ROWTYPE;
  v_match_id UUID;
  v_recent_count INTEGER;
  v_today_miss_count INTEGER := 0;
  v_bucket TEXT;
  v_body TEXT;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  SELECT COALESCE(NULLIF(trim(timezone), ''), 'Asia/Ho_Chi_Minh')
  INTO v_tz
  FROM public.couples
  WHERE id = p_couple_id;

  -- Idempotency check (retry/reconnect safe)
  SELECT * INTO v_existing
  FROM public.touch_events
  WHERE sender_id = v_uid AND client_event_id = p_client_event_id;
  IF FOUND THEN
    SELECT COUNT(*) INTO v_today_miss_count
    FROM public.touch_events
    WHERE couple_id = p_couple_id
      AND kind = 'miss'
      AND (created_at AT TIME ZONE v_tz)::date = (now() AT TIME ZONE v_tz)::date;

    RETURN jsonb_build_object(
      'touch_id', v_existing.id,
      'matched', v_existing.matched_with_id IS NOT NULL,
      'today_miss_count', v_today_miss_count,
      'idempotent_replay', true
    );
  END IF;

  -- Rate limit: max 12 rapid touches per minute per sender
  SELECT COUNT(*) INTO v_recent_count
  FROM public.touch_events
  WHERE sender_id = v_uid AND couple_id = p_couple_id AND created_at > now() - interval '60 seconds';
  IF v_recent_count >= 12 THEN
    RAISE EXCEPTION 'TOUCH_RATE_LIMITED';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);
  v_partner_id := public.active_partner_id(p_couple_id);

  INSERT INTO public.touch_events (couple_id, sender_id, pair_version, client_event_id, kind, note)
  VALUES (p_couple_id, v_uid, v_pv, p_client_event_id, p_kind, p_note)
  RETURNING * INTO v_touch;

  SELECT COUNT(*) INTO v_today_miss_count
  FROM public.touch_events
  WHERE couple_id = p_couple_id
    AND kind = 'miss'
    AND (created_at AT TIME ZONE v_tz)::date = (now() AT TIME ZONE v_tz)::date;

  -- 30-second server-clock mutual Miss match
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

      RETURN jsonb_build_object(
        'touch_id', v_touch.id,
        'matched', true,
        'match_id', v_match_id,
        'today_miss_count', v_today_miss_count,
        'idempotent_replay', false
      );
    END IF;
  END IF;

  -- Contextual yet privacy-safe lock-screen body per touch kind (never leaks raw private note text)
  v_body := CASE p_kind
    WHEN 'miss' THEN 'Người ấy vừa gửi nhịp tim nhớ bạn'
    WHEN 'hug' THEN 'Người ấy vừa gửi một cái ôm ấm lên màn hình'
    WHEN 'kiss' THEN 'Người ấy vừa gửi một nụ hôn gió lên màn hình'
    WHEN 'heart' THEN 'Người ấy vừa thả tim lên màn hình của bạn'
    WHEN 'poke' THEN 'Người ấy vừa chọc nhẹ để gọi bạn'
    WHEN 'pat' THEN 'Người ấy vừa xoa đầu bạn'
    WHEN 'note' THEN 'Người ấy vừa dán một tờ giấy nhớ lên màn hình'
    WHEN 'makeup' THEN 'Người ấy vừa gửi lời làm hòa'
    WHEN 'cheer' THEN 'Người ấy vừa gửi lời động viên đến bạn'
    WHEN 'goodnight' THEN 'Người ấy vừa chúc bạn ngủ ngon'
    WHEN 'goodmorning' THEN 'Người ấy vừa gửi lời chào buổi sáng'
    WHEN 'date_invite' THEN 'Người ấy vừa rủ bạn đi chơi'
    ELSE 'Người ấy vừa gửi một tương tác lên màn hình'
  END;

  v_bucket := to_char(date_trunc('minute', now()), 'YYYYMMDDHH24MI');
  INSERT INTO public.notification_outbox (couple_id, pair_version, recipient_id, event_type, dedup_key, deep_link, discreet_body)
  VALUES (p_couple_id, v_pv, v_partner_id, 'touch', 'touch:' || p_kind || ':' || v_bucket, 'ustwo://touch/' || p_kind, v_body)
  ON CONFLICT (recipient_id, dedup_key) DO NOTHING;

  RETURN jsonb_build_object(
    'touch_id', v_touch.id,
    'matched', false,
    'today_miss_count', v_today_miss_count,
    'idempotent_replay', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.send_touch(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_touch(UUID, TEXT, TEXT, TEXT) TO authenticated;
