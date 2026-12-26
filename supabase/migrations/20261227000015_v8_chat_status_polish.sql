-- V8 Polish:
-- 1. recall_message also clears is_pinned = false and deletes reactions on recalled message
-- 2. clear_own_status RPC so deleting own status persists cleanly to Supabase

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
      sticker_key = NULL,
      is_pinned = false
  WHERE id = p_message_id;

  DELETE FROM public.message_reactions WHERE message_id = p_message_id;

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

REVOKE ALL ON FUNCTION public.recall_message(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.recall_message(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.clear_own_status(p_couple_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  DELETE FROM public.statuses
  WHERE user_id = auth.uid() AND couple_id = p_couple_id;
END;
$$;

REVOKE ALL ON FUNCTION public.clear_own_status(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.clear_own_status(UUID) TO authenticated;
