-- Let the account holder adjust supplementary Widget fields on an existing paired device.
CREATE OR REPLACE FUNCTION public.set_widget_grant_extras(p_grant_id uuid, p_allow_extras boolean)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_updated boolean := false;
BEGIN
  IF v_uid IS NULL OR NOT public.has_active_device_session(v_uid) THEN
    RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED';
  END IF;

  UPDATE public.widget_grants g
  SET allow_extras = coalesce(p_allow_extras, false)
  WHERE g.id = p_grant_id
    AND g.user_id = v_uid
    AND g.companion_type IN ('widgetkit', 'scriptable')
    AND g.is_active AND g.revoked_at IS NULL AND g.expires_at > now()
    AND EXISTS (
      SELECT 1 FROM public.couples c
      WHERE c.id = g.couple_id AND c.status = 'active' AND c.pair_version = g.pair_version
    );
  v_updated := FOUND;
  IF NOT v_updated THEN RAISE EXCEPTION 'WIDGET_GRANT_NOT_FOUND_OR_EXPIRED'; END IF;
  RETURN v_updated;
END;
$$;

REVOKE ALL ON FUNCTION public.set_widget_grant_extras(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_widget_grant_extras(uuid, boolean) TO authenticated;

-- Private per-message views keep unread state independent from shared read receipts.
CREATE TABLE IF NOT EXISTS public.chat_message_views (
  message_id uuid NOT NULL REFERENCES public.messages(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id uuid NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  pair_version integer NOT NULL,
  viewed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (message_id, user_id)
);
ALTER TABLE public.chat_message_views ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat_message_views FROM PUBLIC, anon, authenticated;
CREATE INDEX IF NOT EXISTS idx_messages_chat_unread
  ON public.messages (couple_id, pair_version, seq)
  WHERE recalled_at IS NULL;

-- Establish a clean unread baseline so previously read conversation history does not
-- appear as a fresh badge immediately after this migration is deployed.
INSERT INTO public.chat_message_views (message_id, user_id, couple_id, pair_version)
SELECT m.id, cm.user_id, c.id, c.pair_version
FROM public.couples c
JOIN public.couple_members cm ON cm.couple_id = c.id
JOIN public.messages m ON m.couple_id = c.id AND m.pair_version = c.pair_version
WHERE c.status = 'active' AND cm.confirmed_at IS NOT NULL AND cm.rejected_at IS NULL
  AND m.sender_id <> cm.user_id AND m.kind <> 'system' AND m.recalled_at IS NULL
  AND (m.scheduled_for IS NULL OR m.scheduled_for <= now())
  AND (m.expires_at IS NULL OR m.expires_at > now())
ON CONFLICT (message_id, user_id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.count_unread_chat_messages(p_couple_id uuid)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_pair_version integer;
  v_count integer := 0;
BEGIN
  IF v_uid IS NULL OR NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  SELECT pair_version INTO v_pair_version
  FROM public.couples WHERE id = p_couple_id AND status = 'active';
  IF v_pair_version IS NULL THEN RAISE EXCEPTION 'ACTIVE_COUPLE_REQUIRED'; END IF;

  SELECT count(*)::integer INTO v_count
  FROM public.messages m
  WHERE m.couple_id = p_couple_id AND m.pair_version = v_pair_version
    AND m.sender_id <> v_uid
    AND m.kind <> 'system' AND m.recalled_at IS NULL
    AND (m.scheduled_for IS NULL OR m.scheduled_for <= now())
    AND (m.expires_at IS NULL OR m.expires_at > now())
    AND NOT EXISTS (
      SELECT 1 FROM public.chat_message_views v
      WHERE v.message_id = m.id AND v.user_id = v_uid AND v.couple_id = p_couple_id
        AND v.pair_version = v_pair_version
    );
  RETURN coalesce(v_count, 0);
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_chat_read(p_couple_id uuid, p_through_seq bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_pair_version integer;
BEGIN
  IF v_uid IS NULL OR NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;
  SELECT pair_version INTO v_pair_version
  FROM public.couples WHERE id = p_couple_id AND status = 'active';
  IF v_pair_version IS NULL THEN RAISE EXCEPTION 'ACTIVE_COUPLE_REQUIRED'; END IF;

  INSERT INTO public.chat_message_views (message_id, user_id, couple_id, pair_version)
  SELECT m.id, v_uid, p_couple_id, v_pair_version
  FROM public.messages m
  WHERE m.couple_id = p_couple_id AND m.pair_version = v_pair_version
    AND m.sender_id <> v_uid AND m.seq <= greatest(coalesce(p_through_seq, 0), 0)
    AND m.kind <> 'system' AND m.recalled_at IS NULL
    AND (m.scheduled_for IS NULL OR m.scheduled_for <= now())
    AND (m.expires_at IS NULL OR m.expires_at > now())
  ON CONFLICT (message_id, user_id) DO NOTHING;

  RETURN public.count_unread_chat_messages(p_couple_id);
END;
$$;

REVOKE ALL ON FUNCTION public.count_unread_chat_messages(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.count_unread_chat_messages(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.mark_chat_read(uuid, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_chat_read(uuid, bigint) TO authenticated;
