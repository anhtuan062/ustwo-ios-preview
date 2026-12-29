-- Isolated live PostgreSQL checks for the additive B06-B11C gallery migration.
BEGIN;
CREATE SCHEMA IF NOT EXISTS storage;
CREATE TABLE IF NOT EXISTS storage.objects (
  bucket_id TEXT NOT NULL,
  name TEXT NOT NULL,
  PRIMARY KEY (bucket_id, name)
);
CREATE SCHEMA IF NOT EXISTS auth;
CREATE TABLE IF NOT EXISTS auth.users (id UUID PRIMARY KEY, email TEXT UNIQUE);
CREATE OR REPLACE FUNCTION auth.uid() RETURNS UUID LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::UUID;
$$;

INSERT INTO auth.users(id, email) VALUES
  ('a1100000-0000-0000-0000-000000000001', 'pin-a@ustwo.test'),
  ('a1100000-0000-0000-0000-000000000002', 'pin-b@ustwo.test'),
  ('a1100000-0000-0000-0000-000000000003', 'pin-outsider@ustwo.test')
ON CONFLICT DO NOTHING;
INSERT INTO public.profiles(id, display_name) VALUES
  ('a1100000-0000-0000-0000-000000000001', 'Pin A'),
  ('a1100000-0000-0000-0000-000000000002', 'Pin B'),
  ('a1100000-0000-0000-0000-000000000003', 'Pin outsider')
ON CONFLICT DO NOTHING;

INSERT INTO public.couples(id, status, timezone) VALUES
  ('a1100000-0000-0000-0000-000000000010', 'active', 'Asia/Ho_Chi_Minh');
INSERT INTO public.couple_members(couple_id, user_id, seat, confirmed_at) VALUES
  ('a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000001', 1, now()),
  ('a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000002', 2, now());
INSERT INTO public.device_sessions(id, user_id, device_identifier, device_name) VALUES
  ('a1100000-0000-0000-0000-000000000021', 'a1100000-0000-0000-0000-000000000001', 'pin-device-a', 'Pin test A'),
  ('a1100000-0000-0000-0000-000000000022', 'a1100000-0000-0000-0000-000000000002', 'pin-device-b', 'Pin test B'),
  ('a1100000-0000-0000-0000-000000000023', 'a1100000-0000-0000-0000-000000000003', 'pin-device-out', 'Pin outsider');

INSERT INTO storage.objects(bucket_id, name) VALUES
  ('ustwo-media', 'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000031/original'),
  ('ustwo-media', 'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000031/thumb.jpg'),
  ('ustwo-media', 'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000032/original'),
  ('ustwo-media', 'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000032/thumb.jpg'),
  ('ustwo-media', 'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000033/original'),
  ('ustwo-media', 'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000034/original'),
  ('ustwo-media', 'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000034/thumb.jpg');
INSERT INTO public.media(id, couple_id, owner_id, pair_version, storage_path, thumbnail_path, media_kind, mime_type, byte_size, status)
VALUES
  ('a1100000-0000-0000-0000-000000000031', 'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000001', 1,
   'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000031/original',
   'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000031/thumb.jpg', 'photo', 'image/jpeg', 1000, 'ready'),
  ('a1100000-0000-0000-0000-000000000032', 'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000001', 1,
   'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000032/original',
   'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000032/thumb.jpg', 'photo', 'image/jpeg', 1000, 'reserved'),
  ('a1100000-0000-0000-0000-000000000033', 'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000001', 1,
   'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000033/original',
   'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000033/thumb.jpg', 'photo', 'image/jpeg', 1000, 'reserved'),
  ('a1100000-0000-0000-0000-000000000034', 'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000001', 1,
   'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000034/original',
   'a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-000000000034/thumb.jpg', 'video', 'video/mp4', 1000, 'reserved');

GRANT USAGE ON SCHEMA public, auth TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'a1100000-0000-0000-0000-000000000001', true);
SELECT set_config('app.device_session_id', 'a1100000-0000-0000-0000-000000000021', true);

DO $$
DECLARE
  v_pin UUID := 'a1100000-0000-0000-0000-000000000041';
  v_op UUID := 'a1100000-0000-0000-0000-000000000051';
  v_saved JSONB;
  v_replay JSONB;
  v_count INTEGER;
  v_revision INTEGER;
  v_media UUID;
  v_creator UUID;
  v_state JSONB;
  v_delete_result JSONB;
  v_visit_date TIMESTAMPTZ := now();
BEGIN
  INSERT INTO public.memory_pins(id, couple_id, created_by, title, status, latitude, longitude, media_id)
  VALUES (v_pin, 'a1100000-0000-0000-0000-000000000010', auth.uid(), 'Ghim cũ', 'visited', 21.05, 105.82,
          'a1100000-0000-0000-0000-000000000031');
  SELECT count(*) INTO v_count FROM public.memory_pin_photos WHERE pin_id = v_pin;
  ASSERT v_count = 1, 'legacy cover is represented as the first gallery item';
  v_state := public.inspect_memory_pin_photo_upload('a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000032');
  ASSERT v_state->>'status' = 'reserved' AND (v_state->>'original_exists')::BOOLEAN AND (v_state->>'thumbnail_exists')::BOOLEAN,
    'upload inspection reports a complete reserved photo without changing it';
  v_state := public.inspect_memory_pin_photo_upload('a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000033');
  ASSERT NOT (v_state->>'thumbnail_exists')::BOOLEAN, 'upload inspection identifies a missing thumbnail for safe retry';
  v_state := public.inspect_memory_pin_photo_upload('a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000034');
  ASSERT v_state->>'media_kind' = 'video' AND v_state->>'status' = 'reserved', 'upload inspection accepts a reserved gallery video';
  BEGIN
    PERFORM public.save_memory_pin_gallery(
      'a1100000-0000-0000-0000-000000000010', v_pin, 0, gen_random_uuid(), 'Hồ Tây',
      NULL, 'visited', 21.05, 105.82, now(), NULL,
      ARRAY['a1100000-0000-0000-0000-000000000031'::UUID, 'a1100000-0000-0000-0000-000000000033'::UUID]
    );
    RAISE EXCEPTION 'expected incomplete thumbnail rejection';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected incomplete thumbnail rejection' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%MEMORY_PIN_MEDIA_UPLOAD_INCOMPLETE%', 'database refuses to commit an incomplete thumbnail';
  END;

  v_saved := public.save_memory_pin_gallery(
    'a1100000-0000-0000-0000-000000000010', v_pin, 0, v_op, 'Hồ Tây',
    'Ghi chú thử', 'visited', 21.05, 105.82, v_visit_date, 'Tây Hồ, Hà Nội',
    ARRAY['a1100000-0000-0000-0000-000000000031'::UUID, 'a1100000-0000-0000-0000-000000000032'::UUID, 'a1100000-0000-0000-0000-000000000034'::UUID]
  );
  v_replay := public.save_memory_pin_gallery(
    'a1100000-0000-0000-0000-000000000010', v_pin, 0, v_op, 'Hồ Tây',
    'Ghi chú thử', 'visited', 21.05, 105.82, v_visit_date, 'Tây Hồ, Hà Nội',
    ARRAY['a1100000-0000-0000-0000-000000000031'::UUID, 'a1100000-0000-0000-0000-000000000032'::UUID, 'a1100000-0000-0000-0000-000000000034'::UUID]
  );
  ASSERT v_saved = v_replay, 'same operation id returns the committed snapshot';
  ASSERT (v_saved->>'revision')::INTEGER = 1, 'metadata and gallery commit increments revision once';
  ASSERT jsonb_array_length(v_saved->'photo_media_ids') = 3, 'ordered gallery contains photos and a video';
  ASSERT (v_saved->>'media_id')::UUID = 'a1100000-0000-0000-0000-000000000031', 'first gallery photo remains the compatibility cover';
  v_state := public.inspect_memory_pin_photo_upload('a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000032');
  ASSERT v_state->>'status' = 'ready', 'committed photo reservation can be verified after a lost reply';
  v_state := public.inspect_memory_pin_photo_upload('a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000034');
  ASSERT v_state->>'status' = 'ready' AND v_state->>'media_kind' = 'video', 'committed gallery video can be verified after a lost reply';

  INSERT INTO public.calendar_events(id, couple_id, created_by, title, starts_at, ends_at, event_kind, timezone)
  VALUES ('a1100000-0000-0000-0000-000000000081', 'a1100000-0000-0000-0000-000000000010', auth.uid(), 'Ngày kỷ niệm test', now(), now(), 'anniversary', 'Asia/Ho_Chi_Minh');
  PERFORM public.add_anniversary_media_attachment(
    'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000081', NULL,
    'a1100000-0000-0000-0000-000000000034'
  );
  PERFORM public.add_anniversary_media_attachment(
    'a1100000-0000-0000-0000-000000000010', NULL, 100, 'a1100000-0000-0000-0000-000000000031'
  );
  SELECT count(*) INTO v_count FROM public.anniversary_media_attachments
  WHERE couple_id = 'a1100000-0000-0000-0000-000000000010' AND calendar_event_id = 'a1100000-0000-0000-0000-000000000081';
  ASSERT v_count = 1, 'anniversary event accepts an uploaded shared video';
  SELECT count(*) INTO v_count FROM public.anniversary_media_attachments
  WHERE couple_id = 'a1100000-0000-0000-0000-000000000010' AND counter_day = 100;
  ASSERT v_count = 1, 'counter day accepts a photo attachment';
  BEGIN
    PERFORM public.add_anniversary_media_attachment(
      'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000081', 100,
      'a1100000-0000-0000-0000-000000000031'
    );
    RAISE EXCEPTION 'expected invalid anniversary target rejection';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected invalid anniversary target rejection' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%INVALID_ANNIVERSARY_MEDIA_TARGET%', 'attachment cannot target an event and counter day at once';
  END;
  PERFORM public.remove_anniversary_media_attachment(
    'a1100000-0000-0000-0000-000000000010', NULL, 100, 'a1100000-0000-0000-0000-000000000031'
  );
  ASSERT EXISTS (SELECT 1 FROM public.media WHERE id = 'a1100000-0000-0000-0000-000000000031'), 'detaching anniversary media keeps the shared source';

  v_saved := public.update_memory_pin_media(v_pin, 'a1100000-0000-0000-0000-000000000032');
  ASSERT (v_saved->>'media_id')::UUID = 'a1100000-0000-0000-0000-000000000032', 'old cover RPC promotes selected cover';
  ASSERT jsonb_array_length(v_saved->'photo_media_ids') = 3, 'old cover RPC preserves the rest of the photo and video gallery';
  SELECT revision INTO v_revision FROM public.memory_pins WHERE id = v_pin;
  BEGIN
    PERFORM public.save_memory_pin_gallery(
      'a1100000-0000-0000-0000-000000000010', v_pin, 0, gen_random_uuid(), 'Stale',
      NULL, 'visited', 21.05, 105.82, now(), NULL,
      ARRAY['a1100000-0000-0000-0000-000000000031'::UUID]
    );
    RAISE EXCEPTION 'expected a stale revision conflict';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected a stale revision conflict' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%MEMORY_PIN_CONFLICT%', 'stale revision is rejected explicitly';
  END;

  PERFORM set_config('request.jwt.claim.sub', 'a1100000-0000-0000-0000-000000000002', true);
  PERFORM set_config('app.device_session_id', 'a1100000-0000-0000-0000-000000000022', true);
  v_saved := public.update_memory_pin_media(v_pin, 'a1100000-0000-0000-0000-000000000031');
  SELECT count(*) INTO v_count FROM public.memory_pin_photos WHERE pin_id = v_pin;
  ASSERT v_count = 3, 'second active partner can change cover without losing photos or video';
  SELECT created_by INTO v_creator FROM public.memory_pins WHERE id = v_pin;
  ASSERT v_creator = 'a1100000-0000-0000-0000-000000000001', 'partner edits never replace the original pin author';
  BEGIN
    PERFORM public.save_memory_pin_gallery(
      'a1100000-0000-0000-0000-000000000010', v_pin, 2, gen_random_uuid(), 'Ngày tương lai',
      NULL, 'visited', 21.05, 105.82, now() + interval '3 days', NULL,
      ARRAY['a1100000-0000-0000-0000-000000000031'::UUID, 'a1100000-0000-0000-0000-000000000032'::UUID]
    );
    RAISE EXCEPTION 'expected future visited date rejection';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected future visited date rejection' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%MEMORY_PIN_VISITED_DATE_IN_FUTURE%', 'server rejects future visited dates in couple timezone';
  END;

  INSERT INTO public.memory_pins(id, couple_id, created_by, title, status, latitude, longitude, media_id)
  VALUES ('a1100000-0000-0000-0000-000000000042', 'a1100000-0000-0000-0000-000000000010',
          auth.uid(), 'Ghim cần gỡ', 'visited', 21.05, 105.82, 'a1100000-0000-0000-0000-000000000031');
  BEGIN
    PERFORM public.delete_memory_pin('a1100000-0000-0000-0000-000000000042', 1, gen_random_uuid());
    RAISE EXCEPTION 'expected stale delete conflict';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected stale delete conflict' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%MEMORY_PIN_CONFLICT%', 'delete refuses a stale revision';
  END;
  v_delete_result := public.delete_memory_pin('a1100000-0000-0000-0000-000000000042', 0, gen_random_uuid());
  ASSERT (v_delete_result->>'deleted')::BOOLEAN, 'delete confirms the server removed the pin';
  ASSERT EXISTS (SELECT 1 FROM public.media WHERE id = 'a1100000-0000-0000-0000-000000000031'),
    'removing a pin does not delete its shared original media';
  v_delete_result := public.delete_memory_pin('a1100000-0000-0000-0000-000000000042', 0, gen_random_uuid());
  ASSERT NOT (v_delete_result->>'deleted')::BOOLEAN AND (v_delete_result->>'already_deleted')::BOOLEAN,
    'repeated delete is explicit and does not report a second row deletion';

  PERFORM set_config('request.jwt.claim.sub', 'a1100000-0000-0000-0000-000000000003', true);
  PERFORM set_config('app.device_session_id', 'a1100000-0000-0000-0000-000000000023', true);
  BEGIN
    PERFORM public.update_memory_pin_media(v_pin, NULL);
    RAISE EXCEPTION 'expected outsider rejection';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected outsider rejection' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%FORBIDDEN_MEMORY_PIN_ACCESS%', 'outsider cannot mutate the couple gallery';
  END;
  BEGIN
    PERFORM public.delete_memory_pin(v_pin, 3, gen_random_uuid());
    RAISE EXCEPTION 'expected outsider delete rejection';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected outsider delete rejection' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%FORBIDDEN_MEMORY_PIN_ACCESS%', 'outsider cannot delete the couple pin';
  END;
  BEGIN
    PERFORM public.inspect_memory_pin_photo_upload('a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000032');
    RAISE EXCEPTION 'expected outsider upload inspection rejection';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected outsider upload inspection rejection' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%FORBIDDEN_COUPLE_ACCESS%', 'outsider cannot inspect a private media reservation';
  END;
  BEGIN
    PERFORM public.add_anniversary_media_attachment(
      'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000081', NULL,
      'a1100000-0000-0000-0000-000000000034'
    );
    RAISE EXCEPTION 'expected outsider anniversary attachment rejection';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected outsider anniversary attachment rejection' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%FORBIDDEN_COUPLE_ACCESS%', 'outsider cannot attach media to a couple anniversary';
  END;

  PERFORM set_config('request.jwt.claim.sub', 'a1100000-0000-0000-0000-000000000001', true);
  PERFORM set_config('app.device_session_id', 'a1100000-0000-0000-0000-000000000021', true);
  SELECT media_id INTO v_media FROM public.memory_pin_photos WHERE pin_id = v_pin ORDER BY position LIMIT 1;
  ASSERT v_media IS NOT NULL, 'gallery still has a cover after partner changes';
  SELECT revision INTO v_revision FROM public.memory_pins WHERE id = v_pin;
  v_saved := public.save_memory_pin_gallery(
    'a1100000-0000-0000-0000-000000000010', v_pin, v_revision, gen_random_uuid(), 'Địa điểm không ảnh',
    NULL, 'visited', 21.05, 105.82, now(), NULL, ARRAY[]::UUID[]
  );
  SELECT count(*) INTO v_count FROM public.memory_pin_photos WHERE pin_id = v_pin;
  ASSERT v_count = 0 AND (v_saved->>'media_id') IS NULL, 'removing the final photo keeps the memory pin';
  ASSERT EXISTS (SELECT 1 FROM public.memory_pins WHERE id = v_pin), 'gallery removal never deletes the pin';
  ASSERT EXISTS (SELECT 1 FROM public.media WHERE id = v_media), 'gallery removal keeps source media intact';
  RAISE NOTICE 'B06-B11C memory pin gallery SQL assertions passed';
END $$;
RESET ROLE;

-- A legacy gallery that predates the ten-photo UI cap is preserved and may only
-- be reordered or reduced; no extra media ID can be appended to it.
INSERT INTO storage.objects(bucket_id, name)
SELECT 'ustwo-media', format('a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-%012s/%s', n, part)
FROM generate_series(60, 71) AS n CROSS JOIN (VALUES ('original'), ('thumb.jpg')) AS files(part);
INSERT INTO public.media(id, couple_id, owner_id, pair_version, storage_path, thumbnail_path, media_kind, mime_type, byte_size, status)
SELECT ('a1100000-0000-0000-0000-' || lpad(n::TEXT, 12, '0'))::UUID,
       'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000001', 1,
       format('a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-%012s/original', n),
       format('a1100000-0000-0000-0000-000000000010/a1100000-0000-0000-0000-%012s/thumb.jpg', n),
       'photo', 'image/jpeg', 1000, 'ready'
FROM generate_series(60, 71) AS n;
INSERT INTO public.memory_pins(id, couple_id, created_by, title, status, latitude, longitude, media_id)
VALUES ('a1100000-0000-0000-0000-000000000080', 'a1100000-0000-0000-0000-000000000010',
        'a1100000-0000-0000-0000-000000000001', 'Ghim legacy 11 ảnh', 'visited', 21.05, 105.82,
        'a1100000-0000-0000-0000-000000000060');
INSERT INTO public.memory_pin_photos(pin_id, media_id, position, added_by)
SELECT 'a1100000-0000-0000-0000-000000000080',
       ('a1100000-0000-0000-0000-' || lpad(n::TEXT, 12, '0'))::UUID, n - 60,
       'a1100000-0000-0000-0000-000000000001'
FROM generate_series(61, 70) AS n;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'a1100000-0000-0000-0000-000000000001', true);
DO $$
DECLARE
  v_ids UUID[];
  v_saved JSONB;
BEGIN
  SELECT array_agg(media_id ORDER BY position) INTO v_ids
  FROM public.memory_pin_photos WHERE pin_id = 'a1100000-0000-0000-0000-000000000080';
  v_saved := public.save_memory_pin_gallery(
    'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000080', 0,
    'a1100000-0000-0000-0000-000000000090', 'Ghim legacy giữ nguyên', NULL, 'visited',
    21.05, 105.82, now(), NULL, v_ids
  );
  ASSERT jsonb_array_length(v_saved->'photo_media_ids') = 11, 'legacy gallery beyond cap is not truncated';
  BEGIN
    PERFORM public.save_memory_pin_gallery(
      'a1100000-0000-0000-0000-000000000010', 'a1100000-0000-0000-0000-000000000080', 1,
      'a1100000-0000-0000-0000-000000000091', 'Ghim legacy giữ nguyên', NULL, 'visited',
      21.05, 105.82, now(), NULL, v_ids || 'a1100000-0000-0000-0000-000000000071'::UUID
    );
    RAISE EXCEPTION 'expected over-cap addition rejection';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'expected over-cap addition rejection' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%MEMORY_PIN_PHOTO_LIMIT%', 'legacy over-cap gallery cannot accept more photos';
  END;
END $$;
RESET ROLE;
ROLLBACK;
