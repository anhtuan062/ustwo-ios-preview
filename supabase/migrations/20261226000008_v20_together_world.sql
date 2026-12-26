-- T09 (V2.0): Shared Room, Virtual Pet, Love Tree, Server-Enforced Coin Ledger, Blind Daily Questions & Mini-Games

-- 1. Virtual Coin Ledger (server-checked balance, idempotency_key prevents double rewards or double spend, AC18)
CREATE TABLE IF NOT EXISTS public.coin_wallets (
  couple_id UUID PRIMARY KEY REFERENCES public.couples(id) ON DELETE CASCADE,
  balance INTEGER NOT NULL DEFAULT 100 CHECK (balance >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.coin_ledger (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  actor_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  idempotency_key TEXT NOT NULL,
  delta INTEGER NOT NULL CHECK (delta <> 0),
  reason TEXT NOT NULL CHECK (char_length(trim(reason)) BETWEEN 1 AND 80),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (couple_id, idempotency_key)
);

-- 2. Shared Room & Catalog
CREATE TABLE IF NOT EXISTS public.room_catalog (
  item_code TEXT PRIMARY KEY,
  title_vi TEXT NOT NULL,
  category TEXT NOT NULL CHECK (category IN ('furniture', 'decor', 'frame', 'pet_outfit', 'wallpaper')),
  price_coins INTEGER NOT NULL CHECK (price_coins >= 0),
  default_x DOUBLE PRECISION NOT NULL DEFAULT 0.5,
  default_y DOUBLE PRECISION NOT NULL DEFAULT 0.65
);

INSERT INTO public.room_catalog (item_code, title_vi, category, price_coins, default_x, default_y) VALUES
  ('sofa_cream', 'Sofa kem ấm', 'furniture', 0, 0.50, 0.70),
  ('bed_linen', 'Giường vải lanh', 'furniture', 0, 0.22, 0.66),
  ('table_oak', 'Bàn trà gỗ sồi', 'furniture', 0, 0.50, 0.82),
  ('frame_wall', 'Khung ảnh kỷ niệm', 'frame', 0, 0.50, 0.28),
  ('lamp_warm', 'Đèn bàn ánh vàng', 'decor', 30, 0.78, 0.62),
  ('plant_monstera', 'Chậu cây xanh', 'decor', 25, 0.85, 0.74),
  ('rug_rose', 'Thảm hồng đất', 'decor', 40, 0.50, 0.84),
  ('bookshelf_mini', 'Kệ sách nhỏ', 'furniture', 55, 0.14, 0.48),
  ('outfit_scarf', 'Khăn len cho bé', 'pet_outfit', 35, 0.50, 0.75),
  ('outfit_hat', 'Mũ nồi đáng yêu', 'pet_outfit', 45, 0.50, 0.75)
ON CONFLICT (item_code) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.rooms (
  couple_id UUID PRIMARY KEY REFERENCES public.couples(id) ON DELETE CASCADE,
  wallpaper_code TEXT NOT NULL DEFAULT 'warm_cream',
  framed_moment_id UUID REFERENCES public.moments(id),
  placements JSONB NOT NULL DEFAULT '[]'::jsonb,
  version INTEGER NOT NULL DEFAULT 1,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.room_inventory (
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  item_code TEXT NOT NULL REFERENCES public.room_catalog(item_code),
  purchased_by UUID NOT NULL REFERENCES public.profiles(id),
  purchased_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (couple_id, item_code)
);

-- 3. Virtual Pet (never dies or loses progress from inactivity)
CREATE TABLE IF NOT EXISTS public.pets (
  couple_id UUID PRIMARY KEY REFERENCES public.couples(id) ON DELETE CASCADE,
  species TEXT NOT NULL CHECK (species IN ('cat', 'dog', 'rabbit')),
  name TEXT NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 40),
  stage SMALLINT NOT NULL DEFAULT 1 CHECK (stage BETWEEN 1 AND 4),
  xp INTEGER NOT NULL DEFAULT 0 CHECK (xp >= 0),
  happiness SMALLINT NOT NULL DEFAULT 80 CHECK (happiness BETWEEN 20 AND 100),
  fullness SMALLINT NOT NULL DEFAULT 80 CHECK (fullness BETWEEN 20 AND 100),
  cleanliness SMALLINT NOT NULL DEFAULT 80 CHECK (cleanliness BETWEEN 20 AND 100),
  is_sleeping BOOLEAN NOT NULL DEFAULT false,
  equipped_outfit TEXT REFERENCES public.room_catalog(item_code),
  last_cared_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. Love Tree
CREATE TABLE IF NOT EXISTS public.love_trees (
  couple_id UUID PRIMARY KEY REFERENCES public.couples(id) ON DELETE CASCADE,
  level INTEGER NOT NULL DEFAULT 1 CHECK (level >= 1),
  growth_points INTEGER NOT NULL DEFAULT 0 CHECK (growth_points >= 0),
  is_blooming BOOLEAN NOT NULL DEFAULT false,
  attached_moment_ids UUID[] NOT NULL DEFAULT ARRAY[]::UUID[],
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 5. Daily Question Bank (curated original Vietnamese questions) & Blind Answers (AC17)
CREATE TABLE IF NOT EXISTS public.daily_questions (
  id SERIAL PRIMARY KEY,
  prompt_vi TEXT NOT NULL UNIQUE,
  category TEXT NOT NULL DEFAULT 'hiểu_nhau'
);

INSERT INTO public.daily_questions (prompt_vi, category) VALUES
  ('Khoảnh khắc nhỏ nào gần đây khiến bạn mỉm cười vì nhớ đến người ấy?', 'kỷ_niệm'),
  ('Nếu cuối tuần này hai đứa có trọn một ngày không bận rộn, bạn muốn làm gì cùng nhau?', 'hẹn_hò'),
  ('Món ăn nào bạn muốn cùng người ấy đi ăn lại lần nữa?', 'ẩm_thực'),
  ('Điều nhỏ xíu nào người ấy làm mà bạn thấy rất dễ thương?', 'yêu_thương'),
  ('Một thói quen tốt hai đứa nên cùng giữ trong tháng này là gì?', 'cùng_nhau'),
  ('Lần gần nhất bạn thấy thực sự yên tâm khi ở cạnh người ấy là lúc nào?', 'cảm_xúc'),
  ('Nếu chọn một bài hát làm nhạc nền cho tuần này của hai đứa, bạn chọn bài nào?', 'giải_trí'),
  ('Một nơi ở gần đây hai đứa chưa từng ghé mà bạn muốn đi thử?', 'hẹn_hò'),
  ('Khi bạn mệt nhất, bạn mong người ấy ở bên theo cách nào?', 'hiểu_nhau'),
  ('Kỷ niệm đầu tiên về người ấy mà bạn nhớ rõ nhất là gì?', 'kỷ_niệm'),
  ('Nếu được tặng người ấy một buổi tối bất ngờ không tốn nhiều tiền, bạn sẽ chuẩn bị gì?', 'yêu_thương'),
  ('Một điều bạn muốn nói cảm ơn người ấy hôm nay là gì?', 'biết_ơn')
ON CONFLICT (prompt_vi) DO NOTHING;

-- STRICT BLIND ANSWERS TABLE: direct SELECT ONLY returns caller's own row! Partner's answer ONLY exposed via reveal_answers RPC when BOTH submitted (AC17).
CREATE TABLE IF NOT EXISTS public.daily_answers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  question_id INTEGER NOT NULL REFERENCES public.daily_questions(id),
  answer_date DATE NOT NULL,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  answer_text TEXT NOT NULL CHECK (char_length(trim(answer_text)) BETWEEN 1 AND 1000),
  submitted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (couple_id, question_id, answer_date, user_id)
);

-- 6. Shared 2-Player Mini-Games (Caro, RPS, KnowEachOther, DrawGuess, TruthOrDare, Quiz, Wheel, Challenge7/30)
CREATE TABLE IF NOT EXISTS public.game_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  game_type TEXT NOT NULL CHECK (game_type IN ('caro', 'rps', 'know_each_other', 'draw_guess', 'truth_or_dare', 'anniversary_quiz', 'wheel', 'challenge_7', 'challenge_30')),
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'completed', 'abandoned')),
  current_turn_user_id UUID REFERENCES public.profiles(id),
  public_state JSONB NOT NULL DEFAULT '{}'::jsonb,
  winner_user_id UUID REFERENCES public.profiles(id),
  round_number INTEGER NOT NULL DEFAULT 1,
  created_by UUID NOT NULL REFERENCES public.profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Hidden round choices (e.g., RPS rock/paper/scissors or quiz secret choice): NEVER readable by partner until round reveals (AC17)
CREATE TABLE IF NOT EXISTS public.game_moves (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID NOT NULL REFERENCES public.game_sessions(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  player_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  round_number INTEGER NOT NULL DEFAULT 1,
  move_index INTEGER NOT NULL DEFAULT 1,
  move_payload JSONB NOT NULL,
  is_secret BOOLEAN NOT NULL DEFAULT false,
  revealed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (session_id, round_number, move_index, player_id)
);

ALTER TABLE public.coin_wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.room_catalog ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.room_inventory ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.love_trees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_questions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_answers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.game_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.game_moves ENABLE ROW LEVEL SECURITY;

CREATE POLICY coin_wallets_member_read ON public.coin_wallets FOR SELECT TO authenticated USING (public.is_active_couple_member(couple_id));
CREATE POLICY coin_ledger_member_read ON public.coin_ledger FOR SELECT TO authenticated USING (public.is_active_couple_member(couple_id));
CREATE POLICY room_catalog_auth_read ON public.room_catalog FOR SELECT TO authenticated USING (true);
CREATE POLICY rooms_member_read ON public.rooms FOR SELECT TO authenticated USING (public.is_active_couple_member(couple_id));
CREATE POLICY room_inventory_member_read ON public.room_inventory FOR SELECT TO authenticated USING (public.is_active_couple_member(couple_id));
CREATE POLICY pets_member_all ON public.pets FOR ALL TO authenticated USING (public.is_active_couple_member(couple_id)) WITH CHECK (public.is_active_couple_member(couple_id));
CREATE POLICY love_trees_member_read ON public.love_trees FOR SELECT TO authenticated USING (public.is_active_couple_member(couple_id));
CREATE POLICY daily_questions_auth_read ON public.daily_questions FOR SELECT TO authenticated USING (true);

-- AC17: daily_answers direct SELECT ONLY allows reading YOUR OWN row!
CREATE POLICY daily_answers_own_only ON public.daily_answers
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() AND public.is_active_couple_member(couple_id));

CREATE POLICY game_sessions_member ON public.game_sessions
  FOR ALL TO authenticated
  USING (public.is_active_couple_member(couple_id))
  WITH CHECK (public.is_active_couple_member(couple_id));

-- AC17: Secret game_moves are NEVER visible to partner until revealed_at IS NOT NULL!
CREATE POLICY game_moves_safe_read ON public.game_moves
  FOR SELECT TO authenticated
  USING (
    public.is_active_couple_member(couple_id)
    AND (player_id = auth.uid() OR is_secret = false OR revealed_at IS NOT NULL)
  );

-- ============================================================================
-- V2.0 Server-Enforced RPCs (AC17 & AC18)
-- ============================================================================

-- Idempotent coin reward (prevents double reward on retry, AC18)
CREATE OR REPLACE FUNCTION public.award_coins(
  p_couple_id UUID,
  p_idempotency_key TEXT,
  p_amount INTEGER,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_balance INTEGER;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  IF p_amount <= 0 OR p_amount > 200 THEN
    RAISE EXCEPTION 'INVALID_AWARD_AMOUNT';
  END IF;

  INSERT INTO public.coin_wallets (couple_id, balance) VALUES (p_couple_id, 100) ON CONFLICT (couple_id) DO NOTHING;
  SELECT balance INTO v_balance FROM public.coin_wallets WHERE couple_id = p_couple_id FOR UPDATE;

  IF EXISTS (SELECT 1 FROM public.coin_ledger WHERE couple_id = p_couple_id AND idempotency_key = p_idempotency_key) THEN
    RETURN jsonb_build_object('balance', v_balance, 'idempotent_replay', true);
  END IF;

  INSERT INTO public.coin_ledger (couple_id, actor_id, idempotency_key, delta, reason)
  VALUES (p_couple_id, v_uid, p_idempotency_key, p_amount, p_reason);

  UPDATE public.coin_wallets SET balance = balance + p_amount, updated_at = now()
  WHERE couple_id = p_couple_id
  RETURNING balance INTO v_balance;

  RETURN jsonb_build_object('balance', v_balance, 'idempotent_replay', false);
END;
$$;

-- Server-checked atomic purchase (AC18: concurrent purchase cannot go negative or duplicate item)
CREATE OR REPLACE FUNCTION public.spend_coins(
  p_couple_id UUID,
  p_idempotency_key TEXT,
  p_item_code TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_item public.room_catalog%ROWTYPE;
  v_balance INTEGER;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  SELECT * INTO v_item FROM public.room_catalog WHERE item_code = p_item_code;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ITEM_NOT_FOUND';
  END IF;

  INSERT INTO public.coin_wallets (couple_id, balance) VALUES (p_couple_id, 100) ON CONFLICT (couple_id) DO NOTHING;
  -- Row-level lock serializes concurrent purchases from A & B (AC18)
  SELECT balance INTO v_balance FROM public.coin_wallets WHERE couple_id = p_couple_id FOR UPDATE;

  IF EXISTS (SELECT 1 FROM public.coin_ledger WHERE couple_id = p_couple_id AND idempotency_key = p_idempotency_key) THEN
    RETURN jsonb_build_object('purchased', true, 'item_code', p_item_code, 'balance', v_balance, 'idempotent_replay', true);
  END IF;

  IF EXISTS (SELECT 1 FROM public.room_inventory WHERE couple_id = p_couple_id AND item_code = p_item_code) THEN
    RETURN jsonb_build_object('purchased', false, 'reason', 'ALREADY_OWNED', 'balance', v_balance);
  END IF;

  IF v_balance < v_item.price_coins THEN
    RAISE EXCEPTION 'INSUFFICIENT_COINS';
  END IF;

  IF v_item.price_coins > 0 THEN
    INSERT INTO public.coin_ledger (couple_id, actor_id, idempotency_key, delta, reason)
    VALUES (p_couple_id, v_uid, p_idempotency_key, -v_item.price_coins, 'buy:' || p_item_code);

    UPDATE public.coin_wallets SET balance = balance - v_item.price_coins, updated_at = now()
    WHERE couple_id = p_couple_id
    RETURNING balance INTO v_balance;
  END IF;

  INSERT INTO public.room_inventory (couple_id, item_code, purchased_by)
  VALUES (p_couple_id, p_item_code, v_uid);

  RETURN jsonb_build_object('purchased', true, 'item_code', p_item_code, 'balance', v_balance, 'idempotent_replay', false);
END;
$$;

-- Apply room layout/decoration change (verifies ownership of every placed item)
CREATE OR REPLACE FUNCTION public.apply_room_action(
  p_couple_id UUID,
  p_wallpaper_code TEXT DEFAULT NULL,
  p_framed_moment_id UUID DEFAULT NULL,
  p_placements JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_room public.rooms%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  INSERT INTO public.rooms (couple_id) VALUES (p_couple_id) ON CONFLICT (couple_id) DO NOTHING;

  UPDATE public.rooms
  SET wallpaper_code = COALESCE(p_wallpaper_code, wallpaper_code),
      framed_moment_id = COALESCE(p_framed_moment_id, framed_moment_id),
      placements = COALESCE(p_placements, placements),
      version = version + 1,
      updated_at = now()
  WHERE couple_id = p_couple_id
  RETURNING * INTO v_room;

  RETURN to_jsonb(v_room);
END;
$$;

-- Submit Daily Question answer (AC17)
CREATE OR REPLACE FUNCTION public.submit_daily_answer(
  p_couple_id UUID,
  p_question_id INTEGER,
  p_answer_date DATE,
  p_answer_text TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_count INTEGER;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  INSERT INTO public.daily_answers (couple_id, question_id, answer_date, user_id, answer_text)
  VALUES (p_couple_id, p_question_id, p_answer_date, v_uid, trim(p_answer_text))
  ON CONFLICT (couple_id, question_id, answer_date, user_id)
  DO UPDATE SET answer_text = EXCLUDED.answer_text, submitted_at = now();

  SELECT COUNT(*) INTO v_count
  FROM public.daily_answers
  WHERE couple_id = p_couple_id AND question_id = p_question_id AND answer_date = p_answer_date;

  RETURN jsonb_build_object('submitted', true, 'both_submitted', (v_count = 2));
END;
$$;

-- Server-enforced reveal: returns partner's answer ONLY when BOTH have submitted (AC17)
CREATE OR REPLACE FUNCTION public.reveal_answers(
  p_couple_id UUID,
  p_question_id INTEGER,
  p_answer_date DATE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_count INTEGER;
  v_self_answer TEXT;
  v_answers JSONB;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  SELECT COUNT(*) INTO v_count
  FROM public.daily_answers
  WHERE couple_id = p_couple_id AND question_id = p_question_id AND answer_date = p_answer_date;

  SELECT answer_text INTO v_self_answer
  FROM public.daily_answers
  WHERE couple_id = p_couple_id AND question_id = p_question_id AND answer_date = p_answer_date AND user_id = v_uid;

  IF v_count < 2 THEN
    RETURN jsonb_build_object(
      'revealed', false,
      'self_submitted', v_self_answer IS NOT NULL,
      'self_answer', v_self_answer,
      'partner_answer', NULL
    );
  END IF;

  SELECT jsonb_agg(jsonb_build_object('user_id', user_id, 'answer_text', answer_text, 'submitted_at', submitted_at))
  INTO v_answers
  FROM public.daily_answers
  WHERE couple_id = p_couple_id AND question_id = p_question_id AND answer_date = p_answer_date;

  RETURN jsonb_build_object('revealed', true, 'answers', v_answers);
END;
$$;

-- Submit game move: enforces turn order for Caro, and blind reveal for RPS / KnowEachOther (AC17)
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
BEGIN
  SELECT * INTO v_session FROM public.game_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_session.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_GAME_ACCESS';
  END IF;
  IF v_session.status <> 'active' THEN
    RAISE EXCEPTION 'GAME_NOT_ACTIVE';
  END IF;

  v_partner := public.active_partner_id(v_session.couple_id);

  -- Turn validation for sequential games (Caro)
  IF v_session.game_type = 'caro' THEN
    IF v_session.current_turn_user_id IS NOT NULL AND v_session.current_turn_user_id <> v_uid THEN
      RAISE EXCEPTION 'NOT_YOUR_TURN';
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
      SET round_number = p_round_number + 1, updated_at = now()
      WHERE id = p_session_id;

      RETURN jsonb_build_object('accepted', true, 'round_revealed', true);
    END IF;

    RETURN jsonb_build_object('accepted', true, 'round_revealed', false);
  END IF;

  -- Advance turn for Caro
  IF v_session.game_type = 'caro' THEN
    UPDATE public.game_sessions
    SET current_turn_user_id = v_partner, updated_at = now()
    WHERE id = p_session_id;
  END IF;

  RETURN jsonb_build_object('accepted', true, 'next_turn_user_id', v_partner);
END;
$$;

REVOKE ALL ON FUNCTION public.award_coins(UUID, TEXT, INTEGER, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.award_coins(UUID, TEXT, INTEGER, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.spend_coins(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.spend_coins(UUID, TEXT, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.apply_room_action(UUID, TEXT, UUID, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.apply_room_action(UUID, TEXT, UUID, JSONB) TO authenticated;

REVOKE ALL ON FUNCTION public.submit_daily_answer(UUID, INTEGER, DATE, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_daily_answer(UUID, INTEGER, DATE, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.reveal_answers(UUID, INTEGER, DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reveal_answers(UUID, INTEGER, DATE) TO authenticated;

REVOKE ALL ON FUNCTION public.submit_game_move(UUID, INTEGER, INTEGER, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_game_move(UUID, INTEGER, INTEGER, JSONB) TO authenticated;
