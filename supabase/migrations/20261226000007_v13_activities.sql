-- T08 (V1.3): Duo Photo Sessions, Mutual Date Sessions, Self-Reported Sleep Logs, Shared Calendar, Lists & Manual Shared Fund

CREATE TABLE IF NOT EXISTS public.duo_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  initiator_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  prompt_text TEXT CHECK (prompt_text IS NULL OR char_length(prompt_text) <= 120),
  timezone TEXT NOT NULL DEFAULT 'Asia/Ho_Chi_Minh',
  status TEXT NOT NULL DEFAULT 'invited' CHECK (status IN ('invited', 'accepted', 'completed', 'declined', 'expired', 'cancelled')),
  seat1_media_id UUID REFERENCES public.media(id),
  seat2_media_id UUID REFERENCES public.media(id),
  combined_media_id UUID REFERENCES public.media(id),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (now() + interval '30 minutes'),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.date_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  started_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  confirmed_by UUID REFERENCES public.profiles(id),
  title TEXT NOT NULL DEFAULT 'Buổi hẹn của hai đứa' CHECK (char_length(trim(title)) BETWEEN 1 AND 120),
  status TEXT NOT NULL DEFAULT 'pending_confirm' CHECK (status IN ('pending_confirm', 'active', 'ended', 'cancelled')),
  started_at TIMESTAMPTZ,
  ended_at TIMESTAMPTZ,
  saved_journal_id UUID REFERENCES public.journal_entries(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Self-reported sleep mode (no passive health tracking)
CREATE TABLE IF NOT EXISTS public.sleep_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  goodnight_note TEXT CHECK (goodnight_note IS NULL OR char_length(goodnight_note) <= 200),
  planned_wake_at TIMESTAMPTZ,
  slept_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  woke_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.calendar_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL CHECK (char_length(trim(title)) BETWEEN 1 AND 120),
  notes TEXT CHECK (notes IS NULL OR char_length(notes) <= 1000),
  place_name TEXT CHECK (place_name IS NULL OR char_length(place_name) <= 120),
  starts_at TIMESTAMPTZ NOT NULL,
  ends_at TIMESTAMPTZ NOT NULL,
  timezone TEXT NOT NULL DEFAULT 'Asia/Ho_Chi_Minh',
  event_kind TEXT NOT NULL DEFAULT 'date' CHECK (event_kind IN ('date', 'anniversary', 'birthday', 'free_slot', 'reminder')),
  rsvp_status TEXT NOT NULL DEFAULT 'pending' CHECK (rsvp_status IN ('pending', 'accepted', 'reschedule_requested', 'declined')),
  proposed_starts_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (ends_at >= starts_at)
);

CREATE INDEX IF NOT EXISTS idx_calendar_events_couple_time ON public.calendar_events(couple_id, starts_at ASC);

CREATE TABLE IF NOT EXISTS public.shared_lists (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  category TEXT NOT NULL CHECK (category IN ('eat', 'play', 'movie', 'gift', 'bucket')),
  title TEXT NOT NULL CHECK (char_length(trim(title)) BETWEEN 1 AND 140),
  note TEXT CHECK (note IS NULL OR char_length(note) <= 400),
  is_completed BOOLEAN NOT NULL DEFAULT false,
  completed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Manual shared fund ledger (explicitly NO bank API integration)
CREATE TABLE IF NOT EXISTS public.shared_fund_entries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  recorded_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  entry_type TEXT NOT NULL CHECK (entry_type IN ('deposit', 'expense')),
  amount_vnd BIGINT NOT NULL CHECK (amount_vnd > 0 AND amount_vnd <= 10000000000),
  category TEXT NOT NULL DEFAULT 'Hẹn hò' CHECK (char_length(trim(category)) BETWEEN 1 AND 50),
  note TEXT CHECK (note IS NULL OR char_length(note) <= 240),
  entry_date DATE NOT NULL DEFAULT CURRENT_DATE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.duo_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.date_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sleep_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calendar_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shared_lists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shared_fund_entries ENABLE ROW LEVEL SECURITY;

CREATE POLICY duo_sessions_member ON public.duo_sessions
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id));

CREATE POLICY date_sessions_member ON public.date_sessions
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id));

CREATE POLICY sleep_logs_member_read ON public.sleep_logs
  FOR SELECT TO authenticated
  USING (public.is_active_couple_member(couple_id));

CREATE POLICY sleep_logs_owner_write ON public.sleep_logs
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND public.is_active_couple_member(couple_id));

CREATE POLICY sleep_logs_owner_update ON public.sleep_logs
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid() AND public.is_active_couple_member(couple_id))
  WITH CHECK (user_id = auth.uid() AND public.is_active_couple_member(couple_id));

CREATE POLICY calendar_events_member ON public.calendar_events
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id));

CREATE POLICY shared_lists_member ON public.shared_lists
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id));

CREATE POLICY shared_fund_member ON public.shared_fund_entries
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id) AND recorded_by = auth.uid());

-- Submit a photo to an active, non-expired Duo session (AC15: prevents mixing expired sessions)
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
    UPDATE public.duo_sessions SET seat1_media_id = p_media_id, status = 'accepted', updated_at = now() WHERE id = p_session_id RETURNING * INTO v_session;
  ELSE
    UPDATE public.duo_sessions SET seat2_media_id = p_media_id, status = 'accepted', updated_at = now() WHERE id = p_session_id RETURNING * INTO v_session;
  END IF;

  IF v_session.seat1_media_id IS NOT NULL AND v_session.seat2_media_id IS NOT NULL THEN
    UPDATE public.duo_sessions SET status = 'completed', updated_at = now() WHERE id = p_session_id RETURNING * INTO v_session;
  END IF;

  RETURN jsonb_build_object(
    'session_id', v_session.id,
    'status', v_session.status,
    'ready_to_compose', (v_session.seat1_media_id IS NOT NULL AND v_session.seat2_media_id IS NOT NULL)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_duo_photo(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_duo_photo(UUID, UUID) TO authenticated;
