-- UsTwo V11: Safe owner-only moment deletion RPC (soft-recalls moment, revokes widget visibility, and recalls linked message)

CREATE OR REPLACE FUNCTION public.delete_own_moment(p_moment_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_moment public.moments%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHENTICATED';
  END IF;

  SELECT * INTO v_moment FROM public.moments WHERE id = p_moment_id FOR UPDATE;
  IF NOT FOUND OR NOT public.is_active_couple_member(v_moment.couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_MOMENT_ACCESS';
  END IF;

  IF v_moment.sender_id <> v_uid THEN
    RAISE EXCEPTION 'ONLY_SENDER_CAN_DELETE_MOMENT';
  END IF;

  UPDATE public.moments
  SET recalled_at = COALESCE(recalled_at, now()),
      allow_widget = false,
      caption = NULL
  WHERE id = p_moment_id;

  UPDATE public.messages
  SET recalled_at = COALESCE(recalled_at, now()),
      body = NULL,
      is_pinned = false
  WHERE moment_id = p_moment_id;

  DELETE FROM public.moment_reactions WHERE moment_id = p_moment_id;

  RETURN jsonb_build_object(
    'deleted', true,
    'moment_id', p_moment_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.delete_own_moment(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_own_moment(UUID) TO authenticated;
