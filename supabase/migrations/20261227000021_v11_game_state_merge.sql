-- UsTwo V11: Atomic JSONB merge in update_game_state so concurrent live game moves, presence pings & emotes never overwrite each other

CREATE OR REPLACE FUNCTION public.update_game_state(
  p_session_id UUID,
  p_public_state JSONB DEFAULT NULL,
  p_next_turn_user_id UUID DEFAULT NULL,
  p_round_number INTEGER DEFAULT NULL,
  p_winner_user_id UUID DEFAULT NULL,
  p_status TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_session public.game_sessions%ROWTYPE;
BEGIN
  SELECT * INTO v_session FROM public.game_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_session.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_GAME_ACCESS';
  END IF;

  UPDATE public.game_sessions
  SET public_state = CASE
        WHEN p_public_state IS NULL THEN public_state
        ELSE COALESCE(public_state, '{}'::jsonb) || p_public_state
      END,
      current_turn_user_id = COALESCE(p_next_turn_user_id, current_turn_user_id),
      round_number = COALESCE(p_round_number, round_number),
      winner_user_id = COALESCE(p_winner_user_id, winner_user_id),
      status = COALESCE(p_status, status),
      updated_at = now()
  WHERE id = p_session_id
  RETURNING * INTO v_session;

  RETURN jsonb_build_object(
    'id', v_session.id,
    'game_type', v_session.game_type,
    'status', v_session.status,
    'current_turn_user_id', v_session.current_turn_user_id,
    'round_number', v_session.round_number,
    'public_state', v_session.public_state,
    'winner_user_id', v_session.winner_user_id,
    'created_by', v_session.created_by
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_game_state(UUID, JSONB, UUID, INTEGER, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_game_state(UUID, JSONB, UUID, INTEGER, UUID, TEXT) TO authenticated;
