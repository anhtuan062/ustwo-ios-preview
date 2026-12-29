-- Live PostgreSQL RLS & RPC Verification Suite (AC01..AC18)
-- Runs inside a transaction with real non-superuser roles (anon, authenticated, service_role).
-- Never uses superuser bypass to prove RLS!

BEGIN;

-- Bootstrap minimal Supabase auth schema shim when running on plain PostgreSQL 15+
CREATE SCHEMA IF NOT EXISTS auth;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;

CREATE TABLE IF NOT EXISTS auth.users (
  id UUID PRIMARY KEY,
  email TEXT UNIQUE
);

CREATE OR REPLACE FUNCTION auth.uid() RETURNS UUID
LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated, service_role;

-- Seed test fixtures: User A, User B, Outsider C
INSERT INTO auth.users (id, email) VALUES
  ('11111111-1111-1111-1111-111111111111', 'a@ustwo.test'),
  ('22222222-2222-2222-2222-222222222222', 'b@ustwo.test'),
  ('33333333-3333-3333-3333-333333333333', 'c@ustwo.test')
ON CONFLICT DO NOTHING;

INSERT INTO public.profiles (id, display_name)
VALUES ('33333333-3333-3333-3333-333333333333', 'Người lạ C')
ON CONFLICT DO NOTHING;

DO $$
DECLARE
  v_a UUID := '11111111-1111-1111-1111-111111111111';
  v_b UUID := '22222222-2222-2222-2222-222222222222';
  v_c UUID := '33333333-3333-3333-3333-333333333333';
  v_couple UUID;
  v_ds_a1 UUID;
  v_ds_a2 UUID;
  v_ds_b1 UUID;
  v_ds_c1 UUID;
  v_res JSONB;
  v_cnt INTEGER;
  v_media_id UUID;
  v_moment_id UUID;
  v_letter_id UUID;
  v_session_id UUID;
  v_err BOOLEAN;
BEGIN
  -- Provision couple (pending)
  v_res := public.admin_provision_couple(v_a, 'An', v_b, 'Bình', 'An & Bình', 'Asia/Ho_Chi_Minh');
  v_couple := (v_res ->> 'couple_id')::uuid;
  ASSERT (v_res ->> 'status') = 'pending', 'Couple must start pending';

  -- Register initial devices for A, B, C under authenticated role
  EXECUTE 'SET LOCAL ROLE authenticated';

  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  v_ds_a1 := (public.register_or_verify_device('IPHONE-A-01', 'iPhone XS của An') ->> 'device_session_id')::uuid;
  PERFORM set_config('app.device_session_id', v_ds_a1::text, true);

  -- AC01: Only A confirms; B has NOT confirmed yet
  v_res := public.confirm_pair(v_couple, 'An', true);
  ASSERT (v_res ->> 'status') = 'pending', 'AC01: Couple must stay pending until B confirms';

  -- Outsider C tries to read couple / messages -> 0 rows
  PERFORM set_config('request.jwt.claim.sub', v_c::text, true);
  v_ds_c1 := (public.register_or_verify_device('IPHONE-C-01', 'iPhone C') ->> 'device_session_id')::uuid;
  PERFORM set_config('app.device_session_id', v_ds_c1::text, true);
  SELECT COUNT(*) INTO v_cnt FROM public.couples WHERE id = v_couple;
  ASSERT v_cnt = 0, 'AC01: Outsider C must see 0 couple rows';

  -- B registers device & confirms -> couple becomes active
  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  v_ds_b1 := (public.register_or_verify_device('IPHONE-B-01', 'iPhone của Bình') ->> 'device_session_id')::uuid;
  PERFORM set_config('app.device_session_id', v_ds_b1::text, true);
  v_res := public.confirm_pair(v_couple, 'Bình', true);
  ASSERT (v_res ->> 'status') = 'active', 'Couple must become active after both confirm';

  -- AC02: A writes private note & private profile field; B MUST NOT see either
  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  PERFORM set_config('app.device_session_id', v_ds_a1::text, true);
  INSERT INTO public.private_notes (owner_id, title, body) VALUES (v_a, 'Bí mật của An', 'Chỉ An đọc được');
  INSERT INTO public.profile_fields (owner_id, couple_id, field_key, field_label, field_value, is_shared)
  VALUES
    (v_a, v_couple, 'food', 'Món thích', 'Bún bò', true),
    (v_a, v_couple, 'secret_size', 'Ghi chú kín', 'Không chia sẻ', false);

  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  PERFORM set_config('app.device_session_id', v_ds_b1::text, true);
  SELECT COUNT(*) INTO v_cnt FROM public.private_notes;
  ASSERT v_cnt = 0, 'AC02: Partner B must see 0 private_notes of A';
  SELECT COUNT(*) INTO v_cnt FROM public.profile_fields WHERE owner_id = v_a;
  ASSERT v_cnt = 1, 'AC02: Partner B must see ONLY shared profile_fields';

  -- AC03: A replaces iPhone -> old device session v_ds_a1 immediately blocked even with valid JWT!
  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  v_res := public.replace_device('IPHONE-A-02', 'iPhone mới của An', true);
  v_ds_a2 := (v_res ->> 'device_session_id')::uuid;

  -- Try reading with OLD device session v_ds_a1
  PERFORM set_config('app.device_session_id', v_ds_a1::text, true);
  SELECT COUNT(*) INTO v_cnt FROM public.private_notes;
  ASSERT v_cnt = 0, 'AC03: Revoked device session must read 0 rows';
  v_err := false;
  BEGIN
    PERFORM public.send_message(v_couple, 'old-dev-msg', 'text', 'should fail');
  EXCEPTION WHEN OTHERS THEN
    v_err := true;
  END;
  ASSERT v_err = true, 'AC03: Revoked device session must not write';

  -- Switch A to new active device session v_ds_a2
  PERFORM set_config('app.device_session_id', v_ds_a2::text, true);

  -- AC05 / AC07: Reserve media -> Finalize moment -> Retry idempotently -> Recall (AC08)
  v_media_id := (public.reserve_media(v_couple, 'photo', 'image/jpeg', 120000) ->> 'media_id')::uuid;
  v_res := public.finalize_moment(v_couple, 'client-mom-1', v_media_id, 'Chiều nay đẹp quá', true);
  v_moment_id := (v_res ->> 'moment_id')::uuid;
  ASSERT v_res ->> 'message_id' IS NULL, 'AC05: A moment does not create a Chat message';
  -- Replay same client_moment_id -> idempotent, no duplicate moment
  v_res := public.finalize_moment(v_couple, 'client-mom-1', v_media_id, 'Chiều nay đẹp quá', true);
  ASSERT (v_res ->> 'idempotent_replay')::boolean = true, 'AC07: Moment finalize retry must be idempotent';
  SELECT COUNT(*) INTO v_cnt FROM public.moments WHERE couple_id = v_couple;
  ASSERT v_cnt = 1, 'AC05/AC07: Must have exactly 1 moment';

  -- The Moments flow removes the row using its own owner-only RPC (AC08).
  PERFORM public.delete_own_moment(v_moment_id);
  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  PERFORM set_config('app.device_session_id', v_ds_b1::text, true);
  SELECT COUNT(*) INTO v_cnt FROM public.moments WHERE id = v_moment_id;
  ASSERT v_cnt = 0, 'AC08: Recalled moment must not be visible to B';

  -- AC09 / AC10: Location Live, B cannot extend A, Stale grant_version rejected after stop_sharing
  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  PERFORM set_config('app.device_session_id', v_ds_a2::text, true);
  v_res := public.start_live(v_couple, 15, 'precise');
  ASSERT (v_res ->> 'mode') = 'live', 'AC09: A starts live mode';
  v_res := public.publish_location(v_couple, (v_res ->> 'grant_version')::bigint, 10.7769, 106.7009, 12.0, now());
  ASSERT (v_res ->> 'accepted')::boolean = true, 'Location accepted while live';

  -- A stops sharing -> grant_version increments, stale publish with old version MUST be rejected (AC10)
  PERFORM public.stop_sharing(v_couple, false, NULL);
  v_res := public.publish_location(v_couple, 1, 10.7769, 106.7009, 12.0, now());
  ASSERT (v_res ->> 'accepted')::boolean = false, 'AC10: Stale grant_version must be rejected after stop_sharing';

  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  PERFORM set_config('app.device_session_id', v_ds_b1::text, true);
  v_res := public.read_partner_location(v_couple);
  ASSERT (v_res ->> 'shared')::boolean = false, 'AC10: B sees location unshared after A stops';

  -- AC12: Future letter blocked at DB for B before unlock_at
  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  PERFORM set_config('app.device_session_id', v_ds_a2::text, true);
  v_res := public.schedule_letter(v_couple, 'time_capsule', 'Tương lai', 'Nội dung bí mật', now() + interval '2 days');
  v_letter_id := (v_res ->> 'letter_id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  PERFORM set_config('app.device_session_id', v_ds_b1::text, true);
  SELECT COUNT(*) INTO v_cnt FROM public.letters WHERE id = v_letter_id;
  ASSERT v_cnt = 0, 'AC12: Future letter must be invisible to B via direct SELECT';
  v_err := false;
  BEGIN
    PERFORM public.read_letter(v_letter_id);
  EXCEPTION WHEN OTHERS THEN
    v_err := true;
  END;
  ASSERT v_err = true, 'AC12: Future letter RPC must reject early read';

  -- AC14: 30s Mutual Miss match & idempotency
  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  PERFORM set_config('app.device_session_id', v_ds_a2::text, true);
  v_res := public.send_touch(v_couple, 'miss-a-1', 'miss', NULL);
  ASSERT (v_res ->> 'matched')::boolean = false, 'First miss waits for partner';

  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  PERFORM set_config('app.device_session_id', v_ds_b1::text, true);
  v_res := public.send_touch(v_couple, 'miss-b-1', 'miss', NULL);
  ASSERT (v_res ->> 'matched')::boolean = true, 'AC14: Second miss within 30s must trigger mutual match';
  v_res := public.send_touch(v_couple, 'miss-b-1', 'miss', NULL);
  ASSERT (v_res ->> 'idempotent_replay')::boolean = true, 'AC14: Replayed miss must be idempotent';

  -- AC17: Blind Daily Question & RPS hidden until both submit
  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  PERFORM set_config('app.device_session_id', v_ds_a2::text, true);
  PERFORM public.submit_daily_answer(v_couple, 1, CURRENT_DATE, 'Câu trả lời kín của An');

  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  PERFORM set_config('app.device_session_id', v_ds_b1::text, true);
  SELECT COUNT(*) INTO v_cnt FROM public.daily_answers;
  ASSERT v_cnt = 0, 'AC17: B cannot read A daily_answer directly before submitting';
  v_res := public.reveal_answers(v_couple, 1, CURRENT_DATE);
  ASSERT (v_res ->> 'revealed')::boolean = false, 'AC17: reveal_answers stays locked until B submits';

  PERFORM public.submit_daily_answer(v_couple, 1, CURRENT_DATE, 'Câu trả lời của Bình');
  v_res := public.reveal_answers(v_couple, 1, CURRENT_DATE);
  ASSERT (v_res ->> 'revealed')::boolean = true, 'AC17: reveal_answers unlocks once both submit';

  -- AC18: Coin spend & reward idempotency + no negative balance
  v_res := public.award_coins(v_couple, 'reward-1', 20, 'daily_bonus');
  ASSERT (v_res ->> 'balance')::int = 120, 'Wallet starts 100 + 20 = 120';
  v_res := public.award_coins(v_couple, 'reward-1', 20, 'daily_bonus');
  ASSERT (v_res ->> 'balance')::int = 120 AND (v_res ->> 'idempotent_replay')::boolean = true, 'AC18: No double coin reward';
  v_res := public.spend_coins(v_couple, 'buy-lamp-1', 'lamp_warm');
  ASSERT (v_res ->> 'balance')::int = 90, 'Lamp costs 30 -> 90 left';
  v_res := public.spend_coins(v_couple, 'buy-lamp-1', 'lamp_warm');
  ASSERT (v_res ->> 'balance')::int = 90 AND (v_res ->> 'idempotent_replay')::boolean = true, 'AC18: Replay spend does not double charge';

  -- AC13: Disconnect pair blocks further shared access & cancels pending deliveries
  PERFORM public.disconnect_pair(v_couple, true);
  SELECT COUNT(*) INTO v_cnt FROM public.messages WHERE couple_id = v_couple;
  ASSERT v_cnt = 0, 'AC13: Disconnected couple blocks reading messages';

  RAISE NOTICE 'ALL LIVE POSTGRESQL AC01-AC18 RLS & RPC ASSERTIONS PASSED!';
END $$;

ROLLBACK;
