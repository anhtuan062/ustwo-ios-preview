-- Anniversary and counter-day media attachments, plus video support for memory pin galleries.
-- Existing photos, pin IDs, positions, and cover IDs remain in place.

CREATE TABLE IF NOT EXISTS public.anniversary_media_attachments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  calendar_event_id UUID REFERENCES public.calendar_events(id) ON DELETE CASCADE,
  counter_day INTEGER,
  media_id UUID NOT NULL REFERENCES public.media(id) ON DELETE RESTRICT,
  position INTEGER NOT NULL CHECK (position >= 0),
  added_by UUID NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT anniversary_media_exact_target CHECK (
    (calendar_event_id IS NOT NULL AND counter_day IS NULL)
    OR (calendar_event_id IS NULL AND counter_day IS NOT NULL AND counter_day > 0)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS anniversary_media_event_media_unique
  ON public.anniversary_media_attachments(couple_id, calendar_event_id, media_id)
  WHERE calendar_event_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS anniversary_media_counter_media_unique
  ON public.anniversary_media_attachments(couple_id, counter_day, media_id)
  WHERE calendar_event_id IS NULL;
CREATE INDEX IF NOT EXISTS anniversary_media_event_order
  ON public.anniversary_media_attachments(couple_id, calendar_event_id, position, created_at)
  WHERE calendar_event_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS anniversary_media_counter_order
  ON public.anniversary_media_attachments(couple_id, counter_day, position, created_at)
  WHERE calendar_event_id IS NULL;

ALTER TABLE public.anniversary_media_attachments ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS anniversary_media_active_member_read ON public.anniversary_media_attachments;
CREATE POLICY anniversary_media_active_member_read
  ON public.anniversary_media_attachments FOR SELECT TO authenticated
  USING (public.is_active_couple_member(couple_id));
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
  ON public.anniversary_media_attachments FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.anniversary_media_attachments TO authenticated;

-- Keep the existing guarded gallery RPCs and add video to their accepted media kinds.
-- pg_get_functiondef preserves the deployed function bodies and grants while applying
-- this additive predicate change to all three existing entry points.
DO $migration$
DECLARE
  v_definition TEXT;
BEGIN
  SELECT pg_get_functiondef('public.guard_memory_pin_legacy_update()'::regprocedure) INTO v_definition;
  IF v_definition IS NULL THEN RAISE EXCEPTION 'MEMORY_PIN_VIDEO_MIGRATION_TARGET_MISSING: legacy guard'; END IF;
  v_definition := replace(v_definition, 'v_media.media_kind <> ''photo''', 'v_media.media_kind NOT IN (''photo'', ''video'')');
  IF strpos(v_definition, 'v_media.media_kind NOT IN (''photo'', ''video'')') = 0 THEN
    RAISE EXCEPTION 'MEMORY_PIN_VIDEO_MIGRATION_TARGET_MISSING: legacy guard predicate';
  END IF;
  EXECUTE v_definition;

  SELECT pg_get_functiondef('public.inspect_memory_pin_photo_upload(uuid,uuid)'::regprocedure) INTO v_definition;
  IF v_definition IS NULL THEN RAISE EXCEPTION 'MEMORY_PIN_VIDEO_MIGRATION_TARGET_MISSING: upload inspector'; END IF;
  v_definition := replace(v_definition, 'v_media.media_kind <> ''photo''', 'v_media.media_kind NOT IN (''photo'', ''video'')');
  v_definition := replace(v_definition, '''status'', v_media.status,', '''status'', v_media.status, ''media_kind'', v_media.media_kind,');
  IF strpos(v_definition, 'v_media.media_kind NOT IN (''photo'', ''video'')') = 0
     OR strpos(v_definition, '''media_kind'', v_media.media_kind') = 0 THEN
    RAISE EXCEPTION 'MEMORY_PIN_VIDEO_MIGRATION_TARGET_MISSING: upload inspector contract';
  END IF;
  EXECUTE v_definition;

  SELECT pg_get_functiondef('public.save_memory_pin_gallery(uuid,uuid,integer,uuid,text,text,text,double precision,double precision,timestamp with time zone,text,uuid[])'::regprocedure) INTO v_definition;
  IF v_definition IS NULL THEN RAISE EXCEPTION 'MEMORY_PIN_VIDEO_MIGRATION_TARGET_MISSING: gallery save'; END IF;
  v_definition := replace(v_definition, 'v_media.media_kind <> ''photo''', 'v_media.media_kind NOT IN (''photo'', ''video'')');
  IF strpos(v_definition, 'v_media.media_kind NOT IN (''photo'', ''video'')') = 0 THEN
    RAISE EXCEPTION 'MEMORY_PIN_VIDEO_MIGRATION_TARGET_MISSING: gallery save predicate';
  END IF;
  EXECUTE v_definition;
END;
$migration$;

CREATE OR REPLACE FUNCTION public.add_anniversary_media_attachment(
  p_couple_id UUID,
  p_calendar_event_id UUID,
  p_counter_day INTEGER,
  p_media_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_media public.media%ROWTYPE;
  v_count INTEGER;
  v_position INTEGER;
  v_attachment public.anniversary_media_attachments%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  IF (p_calendar_event_id IS NOT NULL) = (p_counter_day IS NOT NULL)
     OR (p_counter_day IS NOT NULL AND p_counter_day <= 0) THEN
    RAISE EXCEPTION 'INVALID_ANNIVERSARY_MEDIA_TARGET';
  END IF;
  PERFORM 1 FROM public.couples WHERE id = p_couple_id FOR UPDATE;
  IF p_calendar_event_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.calendar_events e
    WHERE e.id = p_calendar_event_id AND e.couple_id = p_couple_id AND e.event_kind = 'anniversary'
  ) THEN
    RAISE EXCEPTION 'INVALID_ANNIVERSARY_MEDIA_TARGET';
  END IF;

  SELECT * INTO v_media FROM public.media WHERE id = p_media_id FOR SHARE;
  IF NOT FOUND OR v_media.couple_id <> p_couple_id
     OR v_media.media_kind NOT IN ('photo', 'video')
     OR v_media.is_one_time OR (v_media.unlock_at IS NOT NULL AND v_media.unlock_at > now())
     OR v_media.status NOT IN ('reserved', 'ready') THEN
    RAISE EXCEPTION 'INVALID_ANNIVERSARY_MEDIA';
  END IF;
  IF v_media.status = 'reserved' THEN
    IF v_media.owner_id <> v_uid OR v_media.storage_path IS NULL OR v_media.thumbnail_path IS NULL
       OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'ustwo-media' AND o.name = v_media.storage_path)
       OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'ustwo-media' AND o.name = v_media.thumbnail_path) THEN
      RAISE EXCEPTION 'ANNIVERSARY_MEDIA_UPLOAD_INCOMPLETE';
    END IF;
  END IF;

  SELECT * INTO v_attachment FROM public.anniversary_media_attachments a
  WHERE a.couple_id = p_couple_id
    AND a.calendar_event_id IS NOT DISTINCT FROM p_calendar_event_id
    AND a.counter_day IS NOT DISTINCT FROM p_counter_day
    AND a.media_id = p_media_id;
  IF FOUND THEN
    RETURN jsonb_build_object('attachment_id', v_attachment.id, 'position', v_attachment.position, 'already_attached', true);
  END IF;

  SELECT count(*), COALESCE(max(position) + 1, 0) INTO v_count, v_position
  FROM public.anniversary_media_attachments a
  WHERE a.couple_id = p_couple_id
    AND a.calendar_event_id IS NOT DISTINCT FROM p_calendar_event_id
    AND a.counter_day IS NOT DISTINCT FROM p_counter_day;
  IF v_count >= 20 THEN RAISE EXCEPTION 'ANNIVERSARY_MEDIA_LIMIT'; END IF;
  UPDATE public.media SET status = 'ready'
  WHERE id = p_media_id AND couple_id = p_couple_id AND owner_id = v_uid AND status = 'reserved';

  INSERT INTO public.anniversary_media_attachments(couple_id, calendar_event_id, counter_day, media_id, position, added_by)
  VALUES (p_couple_id, p_calendar_event_id, p_counter_day, p_media_id, v_position, v_uid)
  RETURNING * INTO v_attachment;
  RETURN jsonb_build_object('attachment_id', v_attachment.id, 'position', v_attachment.position, 'already_attached', false);
END;
$$;

CREATE OR REPLACE FUNCTION public.remove_anniversary_media_attachment(
  p_couple_id UUID,
  p_calendar_event_id UUID,
  p_counter_day INTEGER,
  p_media_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_deleted INTEGER;
BEGIN
  IF v_uid IS NULL OR NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  IF (p_calendar_event_id IS NOT NULL) = (p_counter_day IS NOT NULL)
     OR (p_counter_day IS NOT NULL AND p_counter_day <= 0) THEN
    RAISE EXCEPTION 'INVALID_ANNIVERSARY_MEDIA_TARGET';
  END IF;
  PERFORM 1 FROM public.couples WHERE id = p_couple_id FOR UPDATE;
  DELETE FROM public.anniversary_media_attachments a
  WHERE a.couple_id = p_couple_id
    AND a.calendar_event_id IS NOT DISTINCT FROM p_calendar_event_id
    AND a.counter_day IS NOT DISTINCT FROM p_counter_day
    AND a.media_id = p_media_id;
  GET DIAGNOSTICS v_deleted = ROW_COUNT;

  WITH ordered AS (
    SELECT id, row_number() OVER (ORDER BY position, created_at, id) - 1 AS next_position
    FROM public.anniversary_media_attachments a
    WHERE a.couple_id = p_couple_id
      AND a.calendar_event_id IS NOT DISTINCT FROM p_calendar_event_id
      AND a.counter_day IS NOT DISTINCT FROM p_counter_day
  )
  UPDATE public.anniversary_media_attachments a SET position = ordered.next_position::INTEGER
  FROM ordered WHERE a.id = ordered.id;
  RETURN jsonb_build_object('deleted', v_deleted > 0);
END;
$$;

REVOKE ALL ON FUNCTION public.add_anniversary_media_attachment(UUID, UUID, INTEGER, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_anniversary_media_attachment(UUID, UUID, INTEGER, UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.remove_anniversary_media_attachment(UUID, UUID, INTEGER, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.remove_anniversary_media_attachment(UUID, UUID, INTEGER, UUID) TO authenticated;
