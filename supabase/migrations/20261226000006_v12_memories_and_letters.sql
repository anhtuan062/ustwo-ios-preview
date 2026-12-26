-- T07 (V1.2): Journal, Albums, Memory Map Pins, Scheduled Letters, Atomic Vouchers, Wishes & Love Reasons

CREATE TABLE IF NOT EXISTS public.journal_entries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  author_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL CHECK (char_length(trim(title)) BETWEEN 1 AND 140),
  entry_date DATE NOT NULL,
  body TEXT NOT NULL DEFAULT '' CHECK (char_length(body) <= 20000),
  media_id UUID REFERENCES public.media(id),
  source_moment_id UUID REFERENCES public.moments(id),
  source_message_id UUID REFERENCES public.messages(id),
  is_reference BOOLEAN NOT NULL DEFAULT true,
  place_name TEXT CHECK (place_name IS NULL OR char_length(place_name) <= 120),
  latitude DOUBLE PRECISION CHECK (latitude IS NULL OR (latitude BETWEEN -90 AND 90)),
  longitude DOUBLE PRECISION CHECK (longitude IS NULL OR (longitude BETWEEN -180 AND 180)),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_journal_couple_date ON public.journal_entries(couple_id, entry_date DESC, created_at DESC);

-- Prevent saving one-time media into journal
CREATE OR REPLACE FUNCTION public.guard_journal_no_one_time()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.media_id IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.media WHERE id = NEW.media_id AND is_one_time = true) THEN
      RAISE EXCEPTION 'ONE_TIME_MEDIA_FORBIDDEN_IN_JOURNAL';
    END IF;
  END IF;
  IF NEW.source_message_id IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.messages WHERE id = NEW.source_message_id AND is_one_time = true) THEN
      RAISE EXCEPTION 'ONE_TIME_MESSAGE_FORBIDDEN_IN_JOURNAL';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_journal_no_one_time ON public.journal_entries;
CREATE TRIGGER trg_guard_journal_no_one_time
  BEFORE INSERT OR UPDATE ON public.journal_entries
  FOR EACH ROW EXECUTE FUNCTION public.guard_journal_no_one_time();

CREATE TABLE IF NOT EXISTS public.albums (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL CHECK (char_length(trim(title)) BETWEEN 1 AND 100),
  album_type TEXT NOT NULL DEFAULT 'custom' CHECK (album_type IN ('custom', 'trip', 'place', 'duo', 'favorites')),
  cover_media_id UUID REFERENCES public.media(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.album_items (
  album_id UUID NOT NULL REFERENCES public.albums(id) ON DELETE CASCADE,
  moment_id UUID NOT NULL REFERENCES public.moments(id) ON DELETE CASCADE,
  added_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  added_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (album_id, moment_id)
);

-- Explicit user-saved memory pins (NEVER derived from background GPS)
CREATE TABLE IF NOT EXISTS public.memory_pins (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL CHECK (char_length(trim(title)) BETWEEN 1 AND 100),
  note TEXT CHECK (note IS NULL OR char_length(note) <= 500),
  status TEXT NOT NULL DEFAULT 'visited' CHECK (status IN ('visited', 'planned')),
  latitude DOUBLE PRECISION NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude DOUBLE PRECISION NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  visited_date DATE,
  media_id UUID REFERENCES public.media(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Unified Letters table: love_letter, open_when, time_capsule, gift_box, voucher, wish, love_reason
CREATE TABLE IF NOT EXISTS public.letters (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  recipient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  letter_type TEXT NOT NULL CHECK (letter_type IN ('love_letter', 'open_when', 'time_capsule', 'gift_box', 'voucher', 'wish', 'love_reason')),
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'scheduled', 'delivered', 'opened', 'cancelled')),
  title TEXT NOT NULL CHECK (char_length(trim(title)) BETWEEN 1 AND 140),
  open_when_prompt TEXT CHECK (open_when_prompt IS NULL OR char_length(open_when_prompt) <= 140),
  body TEXT NOT NULL DEFAULT '' CHECK (char_length(body) <= 20000),
  media_id UUID REFERENCES public.media(id),
  unlock_at TIMESTAMPTZ,
  display_timezone TEXT NOT NULL DEFAULT 'Asia/Ho_Chi_Minh',
  require_biometric BOOLEAN NOT NULL DEFAULT false,
  is_one_time BOOLEAN NOT NULL DEFAULT false,
  opened_at TIMESTAMPTZ,
  voucher_redeemed_at TIMESTAMPTZ,
  voucher_redeemed_by UUID REFERENCES public.profiles(id),
  cancelled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_letters_couple_status ON public.letters(couple_id, status, unlock_at);

-- Scheduled delivery job table (idempotent: at most 1 delivery record per letter) (AC12/AC13)
CREATE TABLE IF NOT EXISTS public.scheduled_deliveries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  letter_id UUID UNIQUE REFERENCES public.letters(id) ON DELETE CASCADE,
  message_id UUID UNIQUE REFERENCES public.messages(id) ON DELETE CASCADE,
  deliver_at TIMESTAMPTZ NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'leased', 'delivered', 'cancelled')),
  leased_until TIMESTAMPTZ,
  delivered_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((letter_id IS NOT NULL)::int + (message_id IS NOT NULL)::int = 1)
);

CREATE INDEX IF NOT EXISTS idx_scheduled_deliveries_due ON public.scheduled_deliveries(status, deliver_at) WHERE status IN ('pending', 'leased');

ALTER TABLE public.journal_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.albums ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.album_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.memory_pins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.letters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scheduled_deliveries ENABLE ROW LEVEL SECURITY;

CREATE POLICY journal_active_member ON public.journal_entries
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id) AND author_id = auth.uid());

CREATE POLICY albums_active_member ON public.albums
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id) AND created_by = auth.uid());

CREATE POLICY album_items_active_member ON public.album_items
  FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.albums a WHERE a.id = album_id AND public.is_active_couple_member(a.couple_id))
  )
  WITH CHECK (
    added_by = auth.uid()
    AND EXISTS (SELECT 1 FROM public.albums a WHERE a.id = album_id AND public.is_active_couple_member(a.couple_id))
  );

CREATE POLICY memory_pins_active_member ON public.memory_pins
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id) AND created_by = auth.uid());

-- STRICT LETTER RLS (AC12):
-- Sender can see own drafts/scheduled/sent; Recipient can NEVER see draft, cancelled, OR future-locked letters before server now() >= unlock_at!
CREATE POLICY letters_sender_all ON public.letters
  FOR SELECT TO authenticated
  USING (sender_id = auth.uid() AND public.is_active_couple_member(couple_id));

CREATE POLICY letters_recipient_unlocked_only ON public.letters
  FOR SELECT TO authenticated
  USING (
    recipient_id = auth.uid()
    AND public.is_active_couple_member(couple_id)
    AND status IN ('scheduled', 'delivered', 'opened')
    AND cancelled_at IS NULL
    AND (unlock_at IS NULL OR unlock_at <= now())
  );

-- scheduled_deliveries: server worker only

-- ============================================================================
-- Letters, Vouchers & Scheduled Delivery RPCs (AC12 / AC13)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.schedule_letter(
  p_couple_id UUID,
  p_letter_type TEXT,
  p_title TEXT,
  p_body TEXT,
  p_unlock_at TIMESTAMPTZ DEFAULT NULL,
  p_display_timezone TEXT DEFAULT 'Asia/Ho_Chi_Minh',
  p_open_when_prompt TEXT DEFAULT NULL,
  p_media_id UUID DEFAULT NULL,
  p_require_biometric BOOLEAN DEFAULT false,
  p_is_one_time BOOLEAN DEFAULT false,
  p_save_as_draft BOOLEAN DEFAULT false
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
  v_status TEXT;
  v_letter public.letters%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_pv := public.active_pair_version(p_couple_id);
  v_partner_id := public.active_partner_id(p_couple_id);

  IF p_save_as_draft THEN
    v_status := 'draft';
  ELSIF p_unlock_at IS NOT NULL AND p_unlock_at > now() THEN
    v_status := 'scheduled';
  ELSE
    v_status := 'delivered';
  END IF;

  IF p_media_id IS NOT NULL THEN
    UPDATE public.media
    SET status = 'ready',
        unlock_at = CASE WHEN v_status = 'scheduled' THEN p_unlock_at ELSE NULL END,
        is_one_time = COALESCE(p_is_one_time, is_one_time)
    WHERE id = p_media_id AND couple_id = p_couple_id AND owner_id = v_uid AND status IN ('reserved', 'ready');
    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVALID_MEDIA_RESERVATION';
    END IF;
  END IF;

  INSERT INTO public.letters (
    couple_id, sender_id, recipient_id, pair_version, letter_type, status,
    title, open_when_prompt, body, media_id, unlock_at, display_timezone,
    require_biometric, is_one_time
  )
  VALUES (
    p_couple_id, v_uid, v_partner_id, v_pv, p_letter_type, v_status,
    p_title, p_open_when_prompt, p_body, p_media_id, p_unlock_at, p_display_timezone,
    COALESCE(p_require_biometric, false), COALESCE(p_is_one_time, false)
  )
  RETURNING * INTO v_letter;

  IF v_status = 'scheduled' THEN
    INSERT INTO public.scheduled_deliveries (couple_id, pair_version, letter_id, deliver_at)
    VALUES (p_couple_id, v_pv, v_letter.id, p_unlock_at);
  ELSIF v_status = 'delivered' THEN
    INSERT INTO public.notification_outbox (couple_id, pair_version, recipient_id, event_type, dedup_key, deep_link, discreet_body)
    VALUES (p_couple_id, v_pv, v_partner_id, 'letter_due', 'letter:' || v_letter.id::text, 'ustwo://letter/' || v_letter.id::text, 'Bạn nhận được một lá thư mới')
    ON CONFLICT (recipient_id, dedup_key) DO NOTHING;
  END IF;

  RETURN jsonb_build_object('letter_id', v_letter.id, 'status', v_letter.status, 'unlock_at', v_letter.unlock_at);
END;
$$;

-- Cancel a letter before unlock (race-safe with worker via FOR UPDATE)
CREATE OR REPLACE FUNCTION public.cancel_letter(p_letter_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_letter public.letters%ROWTYPE;
BEGIN
  SELECT * INTO v_letter FROM public.letters WHERE id = p_letter_id FOR UPDATE;
  IF NOT FOUND OR v_letter.sender_id <> v_uid OR NOT public.is_active_couple_member(v_letter.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_LETTER_CANCEL';
  END IF;
  IF v_letter.status NOT IN ('draft', 'scheduled') THEN
    RAISE EXCEPTION 'LETTER_ALREADY_DELIVERED';
  END IF;
  IF v_letter.unlock_at IS NOT NULL AND now() >= v_letter.unlock_at THEN
    RAISE EXCEPTION 'LETTER_UNLOCK_TIME_PASSED';
  END IF;

  UPDATE public.letters
  SET status = 'cancelled', cancelled_at = now(), updated_at = now()
  WHERE id = p_letter_id;

  UPDATE public.scheduled_deliveries
  SET status = 'cancelled', updated_at = now()
  WHERE letter_id = p_letter_id AND status IN ('pending', 'leased');

  IF v_letter.media_id IS NOT NULL THEN
    UPDATE public.media SET status = 'recalled' WHERE id = v_letter.media_id;
  END IF;

  RETURN jsonb_build_object('letter_id', p_letter_id, 'status', 'cancelled');
END;
$$;

-- Read letter with strict server-clock unlock check (even if worker notification is delayed, recipient can open once now() >= unlock_at!) (AC12)
CREATE OR REPLACE FUNCTION public.read_letter(p_letter_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_letter public.letters%ROWTYPE;
BEGIN
  SELECT * INTO v_letter FROM public.letters WHERE id = p_letter_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_letter.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_LETTER_ACCESS';
  END IF;

  IF v_letter.sender_id = v_uid THEN
    RETURN to_jsonb(v_letter);
  END IF;

  IF v_letter.recipient_id <> v_uid OR v_letter.status IN ('draft', 'cancelled') OR v_letter.cancelled_at IS NOT NULL THEN
    RAISE EXCEPTION 'LETTER_NOT_AVAILABLE';
  END IF;

  IF v_letter.unlock_at IS NOT NULL AND now() < v_letter.unlock_at THEN
    RAISE EXCEPTION 'LETTER_LOCKED_UNTIL_UNLOCK_AT';
  END IF;

  IF v_letter.is_one_time AND v_letter.opened_at IS NOT NULL THEN
    RAISE EXCEPTION 'ONE_TIME_LETTER_ALREADY_OPENED';
  END IF;

  UPDATE public.letters
  SET status = 'opened', opened_at = COALESCE(opened_at, now()), updated_at = now()
  WHERE id = p_letter_id
  RETURNING * INTO v_letter;

  RETURN to_jsonb(v_letter);
END;
$$;

-- Atomic one-time voucher redemption
CREATE OR REPLACE FUNCTION public.redeem_voucher(p_letter_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_letter public.letters%ROWTYPE;
BEGIN
  SELECT * INTO v_letter FROM public.letters WHERE id = p_letter_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_letter.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_VOUCHER_ACCESS';
  END IF;
  IF v_letter.letter_type <> 'voucher' OR v_letter.recipient_id <> v_uid THEN
    RAISE EXCEPTION 'NOT_REDEEMABLE_VOUCHER';
  END IF;
  IF v_letter.unlock_at IS NOT NULL AND now() < v_letter.unlock_at THEN
    RAISE EXCEPTION 'VOUCHER_NOT_YET_UNLOCKED';
  END IF;
  IF v_letter.voucher_redeemed_at IS NOT NULL THEN
    RAISE EXCEPTION 'VOUCHER_ALREADY_REDEEMED';
  END IF;

  UPDATE public.letters
  SET voucher_redeemed_at = now(), voucher_redeemed_by = v_uid, status = 'opened', updated_at = now()
  WHERE id = p_letter_id;

  RETURN jsonb_build_object('letter_id', p_letter_id, 'redeemed', true, 'redeemed_at', now());
END;
$$;

-- Idempotent scheduler worker RPC: delivers due letters & scheduled messages, cancels if couple disconnected (AC12/AC13)
CREATE OR REPLACE FUNCTION public.deliver_due_items(p_limit INTEGER DEFAULT 50)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_item RECORD;
  v_delivered INTEGER := 0;
  v_cancelled INTEGER := 0;
  v_couple RECORD;
  v_letter public.letters%ROWTYPE;
  v_msg public.messages%ROWTYPE;
  v_partner UUID;
BEGIN
  FOR v_item IN
    SELECT *
    FROM public.scheduled_deliveries
    WHERE status = 'pending'
      AND deliver_at <= now()
    ORDER BY deliver_at ASC
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  LOOP
    SELECT id, status, pair_version INTO v_couple FROM public.couples WHERE id = v_item.couple_id;

    -- Re-verify active pair & matching pair_version (AC13)
    IF NOT FOUND OR v_couple.status <> 'active' OR v_couple.pair_version <> v_item.pair_version THEN
      UPDATE public.scheduled_deliveries SET status = 'cancelled', updated_at = now() WHERE id = v_item.id;
      v_cancelled := v_cancelled + 1;
      CONTINUE;
    END IF;

    IF v_item.letter_id IS NOT NULL THEN
      SELECT * INTO v_letter FROM public.letters WHERE id = v_item.letter_id FOR UPDATE;
      IF NOT FOUND OR v_letter.status <> 'scheduled' OR v_letter.cancelled_at IS NOT NULL THEN
        UPDATE public.scheduled_deliveries SET status = 'cancelled', updated_at = now() WHERE id = v_item.id;
        v_cancelled := v_cancelled + 1;
        CONTINUE;
      END IF;

      UPDATE public.letters SET status = 'delivered', updated_at = now() WHERE id = v_letter.id;
      UPDATE public.scheduled_deliveries SET status = 'delivered', delivered_at = now(), updated_at = now() WHERE id = v_item.id;

      INSERT INTO public.notification_outbox (couple_id, pair_version, recipient_id, event_type, dedup_key, deep_link, discreet_body)
      VALUES (v_letter.couple_id, v_couple.pair_version, v_letter.recipient_id, 'letter_due', 'letter:' || v_letter.id::text, 'ustwo://letter/' || v_letter.id::text, 'Một lá thư hẹn giờ đã đến lúc mở')
      ON CONFLICT (recipient_id, dedup_key) DO NOTHING;

      v_delivered := v_delivered + 1;
    ELSIF v_item.message_id IS NOT NULL THEN
      SELECT * INTO v_msg FROM public.messages WHERE id = v_item.message_id FOR UPDATE;
      IF NOT FOUND OR v_msg.recalled_at IS NOT NULL OR v_msg.delivered_at IS NOT NULL THEN
        UPDATE public.scheduled_deliveries SET status = 'cancelled', updated_at = now() WHERE id = v_item.id;
        v_cancelled := v_cancelled + 1;
        CONTINUE;
      END IF;

      SELECT user_id INTO v_partner FROM public.couple_members WHERE couple_id = v_msg.couple_id AND user_id <> v_msg.sender_id LIMIT 1;

      UPDATE public.messages
      SET delivered_at = now(),
          expires_at = CASE WHEN disappear_after_seconds IS NOT NULL THEN now() + make_interval(secs => disappear_after_seconds) ELSE expires_at END
      WHERE id = v_msg.id;

      UPDATE public.scheduled_deliveries SET status = 'delivered', delivered_at = now(), updated_at = now() WHERE id = v_item.id;

      INSERT INTO public.notification_outbox (couple_id, pair_version, recipient_id, event_type, dedup_key, deep_link, discreet_body)
      VALUES (v_msg.couple_id, v_couple.pair_version, v_partner, 'message', 'msg:' || v_msg.id::text, 'ustwo://chat?messageId=' || v_msg.id::text, 'Bạn có tin nhắn mới')
      ON CONFLICT (recipient_id, dedup_key) DO NOTHING;

      v_delivered := v_delivered + 1;
    END IF;
  END LOOP;

  RETURN jsonb_build_object('delivered', v_delivered, 'cancelled', v_cancelled);
END;
$$;

REVOKE ALL ON FUNCTION public.schedule_letter(UUID, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, TEXT, UUID, BOOLEAN, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.schedule_letter(UUID, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, TEXT, UUID, BOOLEAN, BOOLEAN, BOOLEAN) TO authenticated;

REVOKE ALL ON FUNCTION public.cancel_letter(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_letter(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.read_letter(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.read_letter(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.redeem_voucher(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.redeem_voucher(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.deliver_due_items(INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.deliver_due_items(INTEGER) TO service_role;
