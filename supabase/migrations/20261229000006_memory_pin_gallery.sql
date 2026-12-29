-- B06-B11C: ordered multi-photo memory pins. This migration is additive and keeps
-- memory_pins.media_id as the cover for older clients.

ALTER TABLE public.memory_pins
  ADD COLUMN IF NOT EXISTS address_text TEXT,
  ADD COLUMN IF NOT EXISTS revision INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.memory_pins'::regclass AND conname = 'memory_pins_revision_nonnegative'
  ) THEN
    ALTER TABLE public.memory_pins
      ADD CONSTRAINT memory_pins_revision_nonnegative CHECK (revision >= 0);
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS public.memory_pin_photos (
  pin_id UUID NOT NULL REFERENCES public.memory_pins(id) ON DELETE CASCADE,
  media_id UUID NOT NULL REFERENCES public.media(id) ON DELETE RESTRICT,
  position INTEGER NOT NULL CHECK (position >= 0),
  added_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (pin_id, media_id),
  CONSTRAINT memory_pin_photos_position_unique UNIQUE (pin_id, position) DEFERRABLE INITIALLY IMMEDIATE
);
CREATE INDEX IF NOT EXISTS idx_memory_pin_photos_media ON public.memory_pin_photos(media_id);
CREATE INDEX IF NOT EXISTS idx_memory_pin_photos_pin_order ON public.memory_pin_photos(pin_id, position);

-- One-time, idempotent migration of every legacy cover. Keep its original author/time.
INSERT INTO public.memory_pin_photos(pin_id, media_id, position, added_by, created_at)
SELECT p.id, p.media_id, 0, p.created_by, p.created_at
FROM public.memory_pins p
WHERE p.media_id IS NOT NULL
ON CONFLICT (pin_id, media_id) DO NOTHING;

ALTER TABLE public.memory_pin_photos ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS memory_pin_photos_active_member_read ON public.memory_pin_photos;
CREATE POLICY memory_pin_photos_active_member_read ON public.memory_pin_photos
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.memory_pins p
    WHERE p.id = pin_id AND public.is_active_couple_member(p.couple_id)
  ));
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.memory_pin_photos FROM anon, authenticated;
GRANT SELECT ON public.memory_pin_photos TO authenticated;

CREATE TABLE IF NOT EXISTS public.memory_pin_write_receipts (
  pin_id UUID NOT NULL,
  operation_id UUID NOT NULL,
  payload JSONB NOT NULL,
  snapshot JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (pin_id, operation_id)
);
ALTER TABLE public.memory_pin_write_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.memory_pin_write_receipts FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.guard_memory_pin_legacy_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_media public.media%ROWTYPE;
  v_timezone TEXT;
BEGIN
  IF NEW.title IS NULL OR char_length(trim(NEW.title)) NOT BETWEEN 1 AND 100
     OR NEW.note IS NOT NULL AND char_length(NEW.note) > 500
     OR NEW.address_text IS NOT NULL AND char_length(NEW.address_text) > 300 THEN
    RAISE EXCEPTION 'INVALID_MEMORY_PIN_FIELDS';
  END IF;
  IF NEW.status NOT IN ('visited', 'planned')
     OR NEW.latitude IS NULL OR NEW.longitude IS NULL
     OR NEW.latitude NOT BETWEEN -90 AND 90 OR NEW.longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'INVALID_MEMORY_PIN_LOCATION_OR_STATUS';
  END IF;
  IF NEW.status = 'planned' AND NEW.visited_date IS NOT NULL THEN
    RAISE EXCEPTION 'PLANNED_PIN_MUST_NOT_HAVE_VISITED_DATE';
  END IF;
  IF NEW.status = 'visited' AND NEW.visited_date IS NOT NULL THEN
    SELECT timezone INTO v_timezone FROM public.couples WHERE id = NEW.couple_id;
    IF (NEW.visited_date AT TIME ZONE COALESCE(v_timezone, 'Asia/Ho_Chi_Minh'))::DATE
       > (now() AT TIME ZONE COALESCE(v_timezone, 'Asia/Ho_Chi_Minh'))::DATE THEN
      RAISE EXCEPTION 'MEMORY_PIN_VISITED_DATE_IN_FUTURE';
    END IF;
  END IF;
  IF NEW.media_id IS NOT NULL THEN
    SELECT * INTO v_media FROM public.media
    WHERE id = NEW.media_id AND couple_id = NEW.couple_id;
    IF NOT FOUND OR v_media.media_kind <> 'photo' OR v_media.is_one_time
       OR (v_media.unlock_at IS NOT NULL AND v_media.unlock_at > now())
       OR v_media.status NOT IN ('reserved', 'ready') THEN
      RAISE EXCEPTION 'INVALID_MEMORY_PIN_MEDIA';
    END IF;
    IF v_media.owner_id = auth.uid() THEN
      IF NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'ustwo-media' AND o.name = v_media.storage_path)
         OR v_media.thumbnail_path IS NULL
         OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'ustwo-media' AND o.name = v_media.thumbnail_path) THEN
        RAISE EXCEPTION 'MEMORY_PIN_MEDIA_UPLOAD_INCOMPLETE';
      END IF;
    ELSIF NOT (
      EXISTS (SELECT 1 FROM public.moments mo WHERE mo.couple_id = NEW.couple_id AND mo.media_id = v_media.id AND mo.recalled_at IS NULL)
      OR EXISTS (SELECT 1 FROM public.memory_pin_photos ph JOIN public.memory_pins pp ON pp.id = ph.pin_id
                 WHERE pp.couple_id = NEW.couple_id AND ph.media_id = v_media.id)
      OR EXISTS (SELECT 1 FROM public.memory_pins pp WHERE pp.couple_id = NEW.couple_id AND pp.media_id = v_media.id)
    ) THEN
      RAISE EXCEPTION 'MEMORY_PIN_MEDIA_NOT_IN_SHARED_ALBUM';
    END IF;
  END IF;

  IF TG_OP = 'INSERT' THEN
    NEW.revision := COALESCE(NEW.revision, 0);
    NEW.updated_at := COALESCE(NEW.updated_at, now());
    RETURN NEW;
  END IF;
  -- Old clients used upsert with the current editor as created_by. Preserve the
  -- original owner and couple while still allowing their metadata write to work.
  NEW.id := OLD.id;
  NEW.couple_id := OLD.couple_id;
  NEW.created_by := OLD.created_by;
  IF current_setting('ustwo.memory_pin_atomic', true) IS DISTINCT FROM 'on' THEN
    NEW.revision := OLD.revision + 1;
    NEW.updated_at := now();
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_memory_pin_legacy_update ON public.memory_pins;
DROP TRIGGER IF EXISTS trg_guard_memory_pin_media ON public.memory_pins;
CREATE TRIGGER trg_guard_memory_pin_media
  BEFORE INSERT OR UPDATE ON public.memory_pins
  FOR EACH ROW EXECUTE FUNCTION public.guard_memory_pin_legacy_update();

CREATE OR REPLACE FUNCTION public.sync_memory_pin_legacy_cover()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_added_by UUID;
BEGIN
  SET CONSTRAINTS memory_pin_photos_position_unique DEFERRED;
  IF TG_OP = 'INSERT' THEN
    IF NEW.media_id IS NOT NULL THEN
      INSERT INTO public.memory_pin_photos(pin_id, media_id, position, added_by, created_at)
      VALUES (NEW.id, NEW.media_id, 0, NEW.created_by, NEW.created_at)
      ON CONFLICT (pin_id, media_id) DO NOTHING;
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.media_id IS NOT DISTINCT FROM OLD.media_id THEN RETURN NEW; END IF;
  IF current_setting('ustwo.memory_pin_atomic', true) = 'on' THEN RETURN NEW; END IF;

  IF OLD.media_id IS NOT NULL THEN
    DELETE FROM public.memory_pin_photos WHERE pin_id = NEW.id AND media_id = OLD.media_id;
  END IF;
  IF NEW.media_id IS NOT NULL THEN
    SELECT added_by INTO v_added_by FROM public.memory_pin_photos
    WHERE pin_id = NEW.id AND media_id = NEW.media_id;
    UPDATE public.memory_pin_photos SET position = position + 1
    WHERE pin_id = NEW.id AND media_id <> NEW.media_id;
    INSERT INTO public.memory_pin_photos(pin_id, media_id, position, added_by)
    VALUES (NEW.id, NEW.media_id, 0, COALESCE(v_added_by, auth.uid(), NEW.created_by))
    ON CONFLICT (pin_id, media_id) DO UPDATE SET position = 0;
  END IF;
  WITH ordered AS (
    SELECT media_id, row_number() OVER (ORDER BY position, media_id) - 1 AS next_position
    FROM public.memory_pin_photos WHERE pin_id = NEW.id
  )
  UPDATE public.memory_pin_photos ph SET position = ordered.next_position::INTEGER
  FROM ordered WHERE ph.pin_id = NEW.id AND ph.media_id = ordered.media_id;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_memory_pin_legacy_cover ON public.memory_pins;
CREATE TRIGGER trg_sync_memory_pin_legacy_cover
  AFTER INSERT OR UPDATE OF media_id ON public.memory_pins
  FOR EACH ROW EXECUTE FUNCTION public.sync_memory_pin_legacy_cover();

-- Lets the authenticated uploader resume only missing objects for its own photo
-- reservation after a partial upload or a lost network response.
CREATE OR REPLACE FUNCTION public.inspect_memory_pin_photo_upload(p_couple_id UUID, p_media_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_media public.media%ROWTYPE;
  v_uid UUID := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  SELECT * INTO v_media FROM public.media WHERE id = p_media_id FOR SHARE;
  IF NOT FOUND OR v_media.couple_id <> p_couple_id OR v_media.media_kind <> 'photo'
     OR v_media.is_one_time OR (v_media.unlock_at IS NOT NULL AND v_media.unlock_at > now()) THEN
    RAISE EXCEPTION 'INVALID_MEMORY_PIN_MEDIA';
  END IF;
  IF v_media.status = 'reserved' THEN
    IF v_media.owner_id <> v_uid THEN RAISE EXCEPTION 'FORBIDDEN_MEMORY_PIN_MEDIA_UPLOAD'; END IF;
  ELSIF v_media.status = 'ready' THEN
    IF NOT (
      EXISTS (SELECT 1 FROM public.moments mo WHERE mo.couple_id = p_couple_id AND mo.media_id = p_media_id AND mo.recalled_at IS NULL)
      OR EXISTS (SELECT 1 FROM public.memory_pin_photos ph JOIN public.memory_pins p ON p.id = ph.pin_id
                 WHERE p.couple_id = p_couple_id AND ph.media_id = p_media_id)
      OR EXISTS (SELECT 1 FROM public.memory_pins p WHERE p.couple_id = p_couple_id AND p.media_id = p_media_id)
    ) THEN RAISE EXCEPTION 'MEMORY_PIN_MEDIA_NOT_IN_SHARED_ALBUM'; END IF;
  ELSE
    RAISE EXCEPTION 'INVALID_MEMORY_PIN_MEDIA';
  END IF;

  RETURN jsonb_build_object(
    'status', v_media.status,
    'storage_path', v_media.storage_path,
    'thumbnail_path', v_media.thumbnail_path,
    'original_exists', EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'ustwo-media' AND o.name = v_media.storage_path),
    'thumbnail_exists', v_media.thumbnail_path IS NOT NULL AND EXISTS (
      SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'ustwo-media' AND o.name = v_media.thumbnail_path
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.save_memory_pin_gallery(
  p_couple_id UUID,
  p_pin_id UUID,
  p_expected_revision INTEGER,
  p_operation_id UUID,
  p_title TEXT,
  p_note TEXT,
  p_status TEXT,
  p_latitude DOUBLE PRECISION,
  p_longitude DOUBLE PRECISION,
  p_visited_date TIMESTAMPTZ,
  p_address_text TEXT,
  p_media_ids UUID[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_pin public.memory_pins%ROWTYPE;
  v_media public.media%ROWTYPE;
  v_created_here BOOLEAN := false;
  v_current_count INTEGER := 0;
  v_timezone TEXT;
  v_payload JSONB;
  v_receipt_payload JSONB;
  v_snapshot JSONB;
BEGIN
  IF v_uid IS NULL OR NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  SELECT timezone INTO v_timezone FROM public.couples WHERE id = p_couple_id;
  IF p_operation_id IS NULL OR p_pin_id IS NULL THEN RAISE EXCEPTION 'INVALID_MEMORY_PIN_OPERATION'; END IF;
  IF p_title IS NULL OR char_length(trim(p_title)) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'INVALID_MEMORY_PIN_TITLE'; END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 500 THEN RAISE EXCEPTION 'INVALID_MEMORY_PIN_NOTE'; END IF;
  IF p_address_text IS NOT NULL AND char_length(p_address_text) > 300 THEN RAISE EXCEPTION 'INVALID_MEMORY_PIN_ADDRESS'; END IF;
  IF p_status NOT IN ('visited', 'planned') THEN RAISE EXCEPTION 'INVALID_MEMORY_PIN_STATUS'; END IF;
  IF p_status = 'planned' AND p_visited_date IS NOT NULL THEN RAISE EXCEPTION 'PLANNED_PIN_MUST_NOT_HAVE_VISITED_DATE'; END IF;
  IF p_status = 'visited' AND p_visited_date IS NOT NULL
     AND (p_visited_date AT TIME ZONE COALESCE(v_timezone, 'Asia/Ho_Chi_Minh'))::DATE
       > (now() AT TIME ZONE COALESCE(v_timezone, 'Asia/Ho_Chi_Minh'))::DATE THEN
    RAISE EXCEPTION 'MEMORY_PIN_VISITED_DATE_IN_FUTURE';
  END IF;
  IF p_latitude IS NULL OR p_longitude IS NULL OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'INVALID_MEMORY_PIN_COORDINATE';
  END IF;
  p_media_ids := COALESCE(p_media_ids, ARRAY[]::UUID[]);
  IF cardinality(p_media_ids) <> (SELECT count(DISTINCT x) FROM unnest(p_media_ids) AS x) THEN
    RAISE EXCEPTION 'DUPLICATE_MEMORY_PIN_PHOTO';
  END IF;

  SELECT * INTO v_pin FROM public.memory_pins WHERE id = p_pin_id FOR UPDATE;
  IF NOT FOUND THEN
    IF p_expected_revision IS NOT NULL THEN RAISE EXCEPTION 'MEMORY_PIN_CONFLICT'; END IF;
    INSERT INTO public.memory_pins(id, couple_id, created_by, title, note, status, latitude, longitude, visited_date, address_text, revision)
    VALUES (p_pin_id, p_couple_id, v_uid, trim(p_title), p_note, p_status, p_latitude, p_longitude,
            p_visited_date, NULLIF(trim(p_address_text), ''), 0)
    ON CONFLICT (id) DO NOTHING
    RETURNING * INTO v_pin;
    v_created_here := FOUND;
    IF NOT v_created_here THEN
      SELECT * INTO v_pin FROM public.memory_pins WHERE id = p_pin_id FOR UPDATE;
    END IF;
  END IF;
  IF v_pin.couple_id <> p_couple_id OR NOT public.is_active_couple_member(v_pin.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_MEMORY_PIN_ACCESS';
  END IF;

  v_payload := jsonb_build_object(
    'couple_id', p_couple_id, 'pin_id', p_pin_id, 'expected_revision', p_expected_revision,
    'title', trim(p_title), 'note', p_note, 'status', p_status, 'latitude', p_latitude,
    'longitude', p_longitude, 'visited_date', p_visited_date, 'address_text', NULLIF(trim(p_address_text), ''),
    'media_ids', to_jsonb(p_media_ids)
  );
  SELECT payload, snapshot INTO v_receipt_payload, v_snapshot
  FROM public.memory_pin_write_receipts WHERE pin_id = p_pin_id AND operation_id = p_operation_id;
  IF FOUND THEN
    IF v_receipt_payload <> v_payload THEN RAISE EXCEPTION 'MEMORY_PIN_OPERATION_PAYLOAD_MISMATCH'; END IF;
    RETURN v_snapshot;
  END IF;
  IF NOT v_created_here AND (p_expected_revision IS NULL OR p_expected_revision <> v_pin.revision) THEN
    RAISE EXCEPTION 'MEMORY_PIN_CONFLICT';
  END IF;

  SELECT count(*) INTO v_current_count FROM public.memory_pin_photos WHERE pin_id = p_pin_id;
  IF v_current_count > 10 THEN
    IF cardinality(p_media_ids) > v_current_count OR EXISTS (
      SELECT 1 FROM unnest(p_media_ids) requested(media_id)
      WHERE NOT EXISTS (SELECT 1 FROM public.memory_pin_photos current_photo
                        WHERE current_photo.pin_id = p_pin_id AND current_photo.media_id = requested.media_id)
    ) THEN RAISE EXCEPTION 'MEMORY_PIN_PHOTO_LIMIT'; END IF;
  ELSIF cardinality(p_media_ids) > 10 THEN
    RAISE EXCEPTION 'MEMORY_PIN_PHOTO_LIMIT';
  END IF;

  FOR v_media IN
    SELECT m.* FROM unnest(p_media_ids) WITH ORDINALITY requested(media_id, position)
    LEFT JOIN public.media m ON m.id = requested.media_id
    ORDER BY requested.position
  LOOP
    IF v_media.id IS NULL OR v_media.couple_id <> p_couple_id OR v_media.media_kind <> 'photo'
       OR v_media.is_one_time OR v_media.unlock_at IS NOT NULL AND v_media.unlock_at > now()
       OR v_media.status NOT IN ('reserved', 'ready') THEN
      RAISE EXCEPTION 'INVALID_MEMORY_PIN_MEDIA';
    END IF;
    IF v_media.status = 'reserved' THEN
      IF v_media.owner_id <> v_uid OR v_media.storage_path IS NULL OR v_media.thumbnail_path IS NULL
         OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'ustwo-media' AND o.name = v_media.storage_path)
         OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'ustwo-media' AND o.name = v_media.thumbnail_path) THEN
        RAISE EXCEPTION 'MEMORY_PIN_MEDIA_UPLOAD_INCOMPLETE';
      END IF;
    ELSIF NOT (
      EXISTS (SELECT 1 FROM public.moments mo WHERE mo.couple_id = p_couple_id AND mo.media_id = v_media.id AND mo.recalled_at IS NULL)
      OR EXISTS (SELECT 1 FROM public.memory_pin_photos ph JOIN public.memory_pins pp ON pp.id = ph.pin_id
                 WHERE pp.couple_id = p_couple_id AND ph.media_id = v_media.id)
      OR EXISTS (SELECT 1 FROM public.memory_pins pp WHERE pp.couple_id = p_couple_id AND pp.media_id = v_media.id)
    ) THEN
      RAISE EXCEPTION 'MEMORY_PIN_MEDIA_NOT_IN_SHARED_ALBUM';
    END IF;
  END LOOP;

  UPDATE public.media SET status = 'ready'
  WHERE id = ANY(p_media_ids) AND couple_id = p_couple_id AND owner_id = v_uid AND status = 'reserved';

  SET CONSTRAINTS memory_pin_photos_position_unique DEFERRED;
  DELETE FROM public.memory_pin_photos ph
  WHERE ph.pin_id = p_pin_id AND NOT (ph.media_id = ANY(p_media_ids));
  INSERT INTO public.memory_pin_photos(pin_id, media_id, position, added_by)
  SELECT p_pin_id, requested.media_id, (requested.position - 1)::INTEGER, v_uid
  FROM unnest(p_media_ids) WITH ORDINALITY requested(media_id, position)
  ON CONFLICT (pin_id, media_id) DO UPDATE SET position = EXCLUDED.position;

  PERFORM set_config('ustwo.memory_pin_atomic', 'on', true);
  UPDATE public.memory_pins SET
    title = trim(p_title), note = p_note, status = p_status,
    latitude = p_latitude, longitude = p_longitude, visited_date = p_visited_date,
    address_text = NULLIF(trim(p_address_text), ''),
    media_id = CASE WHEN cardinality(p_media_ids) = 0 THEN NULL ELSE p_media_ids[1] END,
    revision = v_pin.revision + 1, updated_at = now()
  WHERE id = p_pin_id RETURNING * INTO v_pin;

  SELECT to_jsonb(v_pin) || jsonb_build_object(
    'photo_media_ids', COALESCE((SELECT jsonb_agg(ph.media_id ORDER BY ph.position)
      FROM public.memory_pin_photos ph WHERE ph.pin_id = p_pin_id), '[]'::JSONB)
  ) INTO v_snapshot;
  INSERT INTO public.memory_pin_write_receipts(pin_id, operation_id, payload, snapshot)
  VALUES (p_pin_id, p_operation_id, v_payload, v_snapshot);
  RETURN v_snapshot;
END;
$$;

CREATE OR REPLACE FUNCTION public.delete_memory_pin(
  p_pin_id UUID,
  p_expected_revision INTEGER,
  p_operation_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_pin public.memory_pins%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS'; END IF;
  SELECT * INTO v_pin FROM public.memory_pins WHERE id = p_pin_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('deleted', false, 'already_deleted', true); END IF;
  IF NOT public.is_active_couple_member(v_pin.couple_id) THEN RAISE EXCEPTION 'FORBIDDEN_MEMORY_PIN_ACCESS'; END IF;
  IF v_pin.revision <> p_expected_revision THEN RAISE EXCEPTION 'MEMORY_PIN_CONFLICT'; END IF;
  DELETE FROM public.memory_pins WHERE id = p_pin_id;
  RETURN jsonb_build_object('deleted', true, 'pin_id', p_pin_id, 'operation_id', p_operation_id);
END;
$$;

-- Keep the old single-cover RPC safe by promoting/detaching within the ordered gallery.
CREATE OR REPLACE FUNCTION public.update_memory_pin_media(p_pin_id UUID, p_media_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_pin public.memory_pins%ROWTYPE;
  v_ids UUID[];
BEGIN
  SELECT * INTO v_pin FROM public.memory_pins WHERE id = p_pin_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_pin.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_MEMORY_PIN_ACCESS';
  END IF;
  IF p_media_id IS NULL THEN
    SELECT COALESCE(array_agg(ph.media_id ORDER BY ph.position), ARRAY[]::UUID[]) INTO v_ids
    FROM public.memory_pin_photos ph WHERE ph.pin_id = p_pin_id AND ph.media_id <> v_pin.media_id;
  ELSE
    SELECT ARRAY[p_media_id] || COALESCE(array_agg(ph.media_id ORDER BY ph.position)
      FILTER (WHERE ph.media_id <> p_media_id), ARRAY[]::UUID[]) INTO v_ids
    FROM public.memory_pin_photos ph WHERE ph.pin_id = p_pin_id;
  END IF;
  RETURN public.save_memory_pin_gallery(
    v_pin.couple_id, v_pin.id, v_pin.revision, gen_random_uuid(), v_pin.title, v_pin.note,
    v_pin.status, v_pin.latitude, v_pin.longitude, v_pin.visited_date, v_pin.address_text, v_ids
  );
END;
$$;

REVOKE ALL ON FUNCTION public.save_memory_pin_gallery(UUID, UUID, INTEGER, UUID, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TIMESTAMPTZ, TEXT, UUID[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_memory_pin_gallery(UUID, UUID, INTEGER, UUID, TEXT, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TIMESTAMPTZ, TEXT, UUID[]) TO authenticated;
REVOKE ALL ON FUNCTION public.inspect_memory_pin_photo_upload(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.inspect_memory_pin_photo_upload(UUID, UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_memory_pin(UUID, INTEGER, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_memory_pin(UUID, INTEGER, UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.update_memory_pin_media(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_memory_pin_media(UUID, UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.guard_memory_pin_legacy_update() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.sync_memory_pin_legacy_cover() FROM PUBLIC, anon, authenticated;
