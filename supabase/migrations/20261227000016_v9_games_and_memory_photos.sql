-- V9: Real 2-player game sessions, strict Caro turn/cell validation, synced game state, and memory pin photo updates

-- 1. Get or create active shared game session for a couple + game_type
CREATE OR REPLACE FUNCTION public.get_or_create_game_session(
  p_couple_id UUID,
  p_game_type TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_session public.game_sessions%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_GAME_ACCESS';
  END IF;

  SELECT * INTO v_session
  FROM public.game_sessions
  WHERE couple_id = p_couple_id
    AND game_type = p_game_type
    AND status = 'active'
  ORDER BY created_at DESC
  LIMIT 1;

  IF NOT FOUND THEN
    INSERT INTO public.game_sessions (
      couple_id, game_type, status, current_turn_user_id, round_number, public_state, created_by
    )
    VALUES (
      p_couple_id, p_game_type, 'active', v_uid, 1, '{}'::jsonb, v_uid
    )
    RETURNING * INTO v_session;
  END IF;

  RETURN jsonb_build_object(
    'id', v_session.id,
    'game_type', v_session.game_type,
    'status', v_session.status,
    'current_turn_user_id', v_session.current_turn_user_id,
    'round_number', v_session.round_number,
    'public_state', COALESCE(v_session.public_state, '{}'::jsonb),
    'winner_user_id', v_session.winner_user_id,
    'created_by', v_session.created_by
  );
END;
$$;

-- 2. Reset a couple's mini-game cleanly (marks old active sessions completed & creates fresh active session)
CREATE OR REPLACE FUNCTION public.reset_game_session(
  p_couple_id UUID,
  p_game_type TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_session public.game_sessions%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_GAME_ACCESS';
  END IF;

  UPDATE public.game_sessions
  SET status = 'completed', updated_at = now()
  WHERE couple_id = p_couple_id
    AND game_type = p_game_type
    AND status = 'active';

  INSERT INTO public.game_sessions (
    couple_id, game_type, status, current_turn_user_id, round_number, public_state, created_by
  )
  VALUES (
    p_couple_id, p_game_type, 'active', v_uid, 1, '{}'::jsonb, v_uid
  )
  RETURNING * INTO v_session;

  RETURN jsonb_build_object(
    'id', v_session.id,
    'game_type', v_session.game_type,
    'status', v_session.status,
    'current_turn_user_id', v_session.current_turn_user_id,
    'round_number', v_session.round_number,
    'public_state', COALESCE(v_session.public_state, '{}'::jsonb),
    'winner_user_id', v_session.winner_user_id,
    'created_by', v_session.created_by
  );
END;
$$;

-- 3. Update synced public_state / turn / round / winner for shared 2-player games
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
  SET public_state = COALESCE(p_public_state, public_state),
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
    'public_state', COALESCE(v_session.public_state, '{}'::jsonb),
    'winner_user_id', v_session.winner_user_id,
    'created_by', v_session.created_by
  );
END;
$$;

-- 4. Strengthen submit_game_move: strict turn order & duplicate-cell guard for Caro
CREATE OR REPLACE FUNCTION public.submit_game_move(
  p_session_id UUID,
  p_round_number INTEGER,
  p_move_index INTEGER,
  p_move_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_partner UUID;
  v_session public.game_sessions%ROWTYPE;
  v_is_secret BOOLEAN;
  v_round_moves INTEGER;
  v_cell TEXT;
BEGIN
  SELECT * INTO v_session FROM public.game_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_session.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_GAME_ACCESS';
  END IF;
  IF v_session.status <> 'active' THEN
    RAISE EXCEPTION 'GAME_NOT_ACTIVE';
  END IF;

  v_partner := public.active_partner_id(v_session.couple_id);

  -- Strict turn + cell occupancy enforcement for Caro (prevents 1 player playing both sides)
  IF v_session.game_type = 'caro' THEN
    IF v_session.current_turn_user_id IS NOT NULL AND v_session.current_turn_user_id <> v_uid THEN
      RAISE EXCEPTION 'NOT_YOUR_TURN';
    END IF;
    v_cell := p_move_payload->>'cell';
    IF v_cell IS NULL OR EXISTS (
      SELECT 1 FROM public.game_moves
      WHERE session_id = p_session_id
        AND round_number = p_round_number
        AND move_payload->>'cell' = v_cell
    ) THEN
      RAISE EXCEPTION 'CELL_ALREADY_TAKEN';
    END IF;
  END IF;

  v_is_secret := v_session.game_type IN ('rps', 'know_each_other', 'anniversary_quiz');

  INSERT INTO public.game_moves (session_id, couple_id, player_id, round_number, move_index, move_payload, is_secret)
  VALUES (p_session_id, v_session.couple_id, v_uid, p_round_number, p_move_index, p_move_payload, v_is_secret)
  ON CONFLICT (session_id, round_number, move_index, player_id) DO NOTHING;

  -- For blind simultaneous games, reveal ONLY when both players submitted for this round (AC17)
  IF v_is_secret THEN
    SELECT COUNT(DISTINCT player_id) INTO v_round_moves
    FROM public.game_moves
    WHERE session_id = p_session_id AND round_number = p_round_number;

    IF v_round_moves = 2 THEN
      UPDATE public.game_moves
      SET revealed_at = now()
      WHERE session_id = p_session_id AND round_number = p_round_number AND revealed_at IS NULL;

      UPDATE public.game_sessions
      SET round_number = GREATEST(round_number, p_round_number + 1), updated_at = now()
      WHERE id = p_session_id;

      RETURN jsonb_build_object('accepted', true, 'round_revealed', true);
    END IF;

    RETURN jsonb_build_object('accepted', true, 'round_revealed', false);
  END IF;

  -- Advance turn for Caro strictly to partner
  IF v_session.game_type = 'caro' THEN
    UPDATE public.game_sessions
    SET current_turn_user_id = v_partner, updated_at = now()
    WHERE id = p_session_id;
  END IF;

  RETURN jsonb_build_object('accepted', true, 'next_turn_user_id', v_partner);
END;
$$;

-- 5. Allow either active couple member to attach/update a couple photo on any Memory Pin
CREATE OR REPLACE FUNCTION public.update_memory_pin_media(
  p_pin_id UUID,
  p_media_id UUID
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

  UPDATE public.memory_pins
  SET media_id = p_media_id
  WHERE id = p_pin_id
  RETURNING * INTO v_pin;

  RETURN jsonb_build_object('id', v_pin.id, 'media_id', v_pin.media_id);
END;
$$;

-- 6. Auto-create couple's shared drawing_sessions row on first submit_stroke (fixes SharedDrawingView FK failure)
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
  IF NOT FOUND THEN
    IF public.is_active_couple_member(p_session_id) THEN
      INSERT INTO public.drawing_sessions (id, couple_id, created_by, title, is_active)
      VALUES (p_session_id, p_session_id, v_uid, 'Bảng vẽ chung', true)
      ON CONFLICT (id) DO NOTHING;
      SELECT * INTO v_session FROM public.drawing_sessions WHERE id = p_session_id;
    END IF;
  END IF;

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

-- 7. Atomic Love Tree watering: persists growth_points + level + is_blooming AND awards +15 coins idempotently
CREATE OR REPLACE FUNCTION public.water_love_tree(
  p_couple_id UUID,
  p_idempotency_key TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_balance INTEGER;
  v_tree public.love_trees%ROWTYPE;
  v_replay BOOLEAN := false;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  INSERT INTO public.coin_wallets (couple_id, balance) VALUES (p_couple_id, 100) ON CONFLICT (couple_id) DO NOTHING;
  INSERT INTO public.love_trees (couple_id, level, growth_points, is_blooming) VALUES (p_couple_id, 1, 0, false) ON CONFLICT (couple_id) DO NOTHING;

  SELECT balance INTO v_balance FROM public.coin_wallets WHERE couple_id = p_couple_id FOR UPDATE;
  SELECT * INTO v_tree FROM public.love_trees WHERE couple_id = p_couple_id FOR UPDATE;

  IF EXISTS (SELECT 1 FROM public.coin_ledger WHERE couple_id = p_couple_id AND idempotency_key = p_idempotency_key) THEN
    v_replay := true;
  ELSE
    INSERT INTO public.coin_ledger (couple_id, actor_id, idempotency_key, delta, reason)
    VALUES (p_couple_id, v_uid, p_idempotency_key, 15, 'water_love_tree');

    UPDATE public.coin_wallets
    SET balance = balance + 15, updated_at = now()
    WHERE couple_id = p_couple_id
    RETURNING balance INTO v_balance;

    UPDATE public.love_trees
    SET growth_points = growth_points + 15,
        level = GREATEST(1, 1 + ((growth_points + 15) / 100)),
        is_blooming = (GREATEST(1, 1 + ((growth_points + 15) / 100)) >= 2),
        updated_at = now()
    WHERE couple_id = p_couple_id
    RETURNING * INTO v_tree;
  END IF;

  RETURN jsonb_build_object(
    'balance', v_balance,
    'level', v_tree.level,
    'growth_points', v_tree.growth_points,
    'is_blooming', v_tree.is_blooming,
    'attached_moment_ids', COALESCE(v_tree.attached_moment_ids, ARRAY[]::UUID[]),
    'idempotent_replay', v_replay
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_or_create_game_session(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_or_create_game_session(UUID, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.reset_game_session(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reset_game_session(UUID, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.update_game_state(UUID, JSONB, UUID, INTEGER, UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_game_state(UUID, JSONB, UUID, INTEGER, UUID, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.submit_game_move(UUID, INTEGER, INTEGER, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_game_move(UUID, INTEGER, INTEGER, JSONB) TO authenticated;

REVOKE ALL ON FUNCTION public.update_memory_pin_media(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_memory_pin_media(UUID, UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.submit_stroke(UUID, TEXT, TEXT, DOUBLE PRECISION, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_stroke(UUID, TEXT, TEXT, DOUBLE PRECISION, JSONB) TO authenticated;

REVOKE ALL ON FUNCTION public.water_love_tree(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.water_love_tree(UUID, TEXT) TO authenticated;
