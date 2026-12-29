-- Invite slots are independent from the fixed two-seat membership table.
CREATE TABLE IF NOT EXISTS public.couple_invite_hosts (
  user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  enabled boolean NOT NULL DEFAULT true
);
ALTER TABLE public.couple_invite_hosts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.couple_invite_hosts FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.couple_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  inviter_id uuid NOT NULL REFERENCES public.profiles(id),
  target_email text NOT NULL CHECK (length(target_email) <= 254),
  status text NOT NULL DEFAULT 'sending' CHECK (status IN ('sending','sent','failed','revoked','claimed')),
  issued_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT now() + interval '1 hour',
  claimed_by uuid REFERENCES public.profiles(id),
  claimed_couple uuid REFERENCES public.couples(id),
  claimed_at timestamptz
);
ALTER TABLE public.couple_invitations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.couple_invitations FROM PUBLIC, anon, authenticated;
CREATE UNIQUE INDEX couple_invitations_open_slot ON public.couple_invitations(inviter_id) WHERE status IN ('sending','sent');

ALTER TABLE public.couples ADD COLUMN intake_invitation_id uuid REFERENCES public.couple_invitations(id);
ALTER TABLE public.couple_members ADD COLUMN setup_completed_version integer;

CREATE OR REPLACE FUNCTION public.onboarding_snapshot()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  u uuid := auth.uid();
  m public.couple_members%ROWTYPE;
  p public.couple_members%ROWTYPE;
  c public.couples%ROWTYPE;
  own public.profiles%ROWTYPE;
  partner public.profiles%ROWTYPE;
  invitation public.couple_invitations%ROWTYPE;
  display_state text;
BEGIN
  IF NOT public.has_active_device_session(u) THEN RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED'; END IF;
  SELECT * INTO own FROM public.profiles WHERE id = u;
  SELECT * INTO m FROM public.couple_members WHERE user_id = u;
  IF NOT FOUND THEN
    SELECT * INTO invitation FROM public.couple_invitations WHERE inviter_id = u ORDER BY issued_at DESC LIMIT 1;
    RETURN jsonb_build_object('state', CASE WHEN NOT EXISTS (SELECT 1 FROM public.couple_invite_hosts WHERE user_id = u AND enabled) THEN 'not_provisioned'
      WHEN invitation.status IN ('sending','sent','failed') AND invitation.expires_at > now() THEN 'invitation_waiting' ELSE 'can_invite' END,
      'display_name', own.display_name, 'invitation', CASE WHEN invitation.status IN ('sending','sent','failed') AND invitation.expires_at > now()
      THEN jsonb_build_object('id', invitation.id, 'email_hint', left(invitation.target_email, 1) || '•••@' || split_part(invitation.target_email,'@',2),
        'status', invitation.status, 'expires_at', invitation.expires_at, 'resend_at', invitation.issued_at + interval '60 seconds') END);
  END IF;
  SELECT * INTO c FROM public.couples WHERE id = m.couple_id;
  SELECT * INTO p FROM public.couple_members WHERE couple_id = c.id AND user_id <> u;
  IF p.user_id IS NULL THEN RAISE EXCEPTION 'PAIR_MEMBERS_UNAVAILABLE'; END IF;
  SELECT * INTO partner FROM public.profiles WHERE id = p.user_id;
  display_state := CASE WHEN c.status = 'active' AND c.intake_invitation_id IS NOT NULL AND m.setup_completed_version IS NULL THEN 'onboarding_success'
    WHEN c.status = 'active' THEN 'active'
    WHEN c.status = 'disconnected' AND (m.rejected_at IS NOT NULL OR p.rejected_at IS NOT NULL) THEN 'reconnect_declined'
    WHEN c.status = 'disconnected' AND m.confirmed_at IS NOT NULL THEN 'reconnect_waiting'
    WHEN c.status = 'disconnected' THEN 'disconnected'
    WHEN m.rejected_at IS NOT NULL OR p.rejected_at IS NOT NULL THEN 'pair_declined'
    WHEN m.confirmed_at IS NOT NULL THEN 'waiting' ELSE 'confirm' END;
  RETURN jsonb_build_object('state', display_state, 'display_name', own.display_name, 'invite_created_pair', c.intake_invitation_id IS NOT NULL,
    'couple', jsonb_build_object('id', c.id, 'status', c.status, 'pair_version', c.pair_version,
      'relationship_name', c.relationship_name, 'start_date', c.start_date, 'day_counter_label', c.day_counter_label,
      'timezone', c.timezone, 'self_confirmed', m.confirmed_at IS NOT NULL, 'partner_confirmed', p.confirmed_at IS NOT NULL,
      'partner_id', p.user_id, 'partner_display_name', partner.display_name, 'self_display_name', own.display_name,
      'self_avatar_media_id', own.avatar_media_id, 'partner_avatar_media_id', CASE WHEN c.status = 'active' THEN partner.avatar_media_id END,
      'cover_media_id', CASE WHEN c.status = 'active' THEN c.cover_media_id END,
      'self_birthday', own.birthday, 'partner_birthday', CASE WHEN c.status = 'active' THEN partner.birthday END));
END;
$$;

CREATE OR REPLACE FUNCTION public.prepare_couple_invitation(p_email text, p_existing uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  u uuid := auth.uid();
  v_email text;
  previous public.couple_invitations%ROWTYPE;
  new_invite public.couple_invitations%ROWTYPE;
BEGIN
  IF NOT public.has_active_device_session(u) THEN RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED'; END IF;
  PERFORM 1 FROM public.profiles WHERE id = u FOR UPDATE;
  IF NOT EXISTS (SELECT 1 FROM public.couple_invite_hosts WHERE user_id = u AND enabled)
     OR EXISTS (SELECT 1 FROM public.couple_members WHERE user_id = u) THEN RAISE EXCEPTION 'INVITE_UNAVAILABLE'; END IF;
  IF p_existing IS NOT NULL THEN
    SELECT * INTO previous FROM public.couple_invitations WHERE id = p_existing AND inviter_id = u FOR UPDATE;
    IF NOT FOUND OR previous.status = 'claimed' OR previous.status = 'revoked' THEN RAISE EXCEPTION 'INVITE_UNAVAILABLE'; END IF;
  ELSE
    SELECT * INTO previous FROM public.couple_invitations WHERE inviter_id = u ORDER BY issued_at DESC LIMIT 1 FOR UPDATE;
  END IF;
  IF previous.issued_at > now() - interval '60 seconds' THEN RAISE EXCEPTION 'RATE_LIMITED'; END IF;
  v_email := lower(btrim(coalesce(p_email, previous.target_email)));
  IF v_email IS NULL OR length(v_email) > 254 OR v_email !~ '^[^[:space:]<>@]+@[^[:space:]<>@]+\.[^[:space:]<>@]+$'
     OR EXISTS (SELECT 1 FROM auth.users a WHERE a.id = u AND lower(a.email) = v_email) THEN
    RAISE EXCEPTION 'INVALID_INVITATION_EMAIL';
  END IF;
  UPDATE public.couple_invitations SET status = 'revoked' WHERE inviter_id = u AND status IN ('sending','sent','failed');
  INSERT INTO public.couple_invitations(inviter_id,target_email) VALUES (u,v_email) RETURNING * INTO new_invite;
  RETURN jsonb_build_object('id', new_invite.id, 'email', v_email);
END;
$$;

CREATE OR REPLACE FUNCTION public.revoke_couple_invitation(p_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF NOT public.has_active_device_session(auth.uid()) THEN RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED'; END IF;
  UPDATE public.couple_invitations SET status = 'revoked' WHERE id = p_id AND inviter_id = auth.uid() AND status IN ('sending','sent','failed');
  RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_invitation_email(p_id uuid, p_sent boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  UPDATE public.couple_invitations SET status = CASE WHEN p_sent THEN 'sent' ELSE 'failed' END
  WHERE id = p_id AND status = 'sending' AND expires_at > now();
  RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION public.invitation_auth_identity(p_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT jsonb_build_object('exists', a.id IS NOT NULL, 'has_password', coalesce(a.encrypted_password <> '',false),
    'confirmed', a.email_confirmed_at IS NOT NULL)
  FROM public.couple_invitations i LEFT JOIN auth.users a ON lower(a.email) = i.target_email
  WHERE i.id = p_id AND i.status = 'sending' AND i.expires_at > now() LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.inspect_couple_invitation(p_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT jsonb_build_object('id', i.id, 'email', i.target_email, 'inviter_name', p.display_name, 'expires_at', i.expires_at,
    'requires_password', NOT coalesce(u.encrypted_password <> '', false))
  FROM public.couple_invitations i JOIN public.profiles p ON p.id = i.inviter_id
  JOIN auth.users u ON u.id = auth.uid() AND lower(u.email) = i.target_email AND u.email_confirmed_at IS NOT NULL
  JOIN public.couple_invite_hosts h ON h.user_id = p.id AND h.enabled
  WHERE i.id = p_id AND i.inviter_id <> u.id AND i.expires_at > now() AND i.status = 'sent'
    AND NOT EXISTS (SELECT 1 FROM public.couple_members WHERE user_id IN (u.id, i.inviter_id));
$$;

CREATE OR REPLACE FUNCTION public.prepare_invited_profile(p_id uuid, p_name text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v jsonb;
BEGIN
  v := public.inspect_couple_invitation(p_id);
  IF v IS NULL OR (v->>'requires_password')::boolean THEN RAISE EXCEPTION 'INVITE_UNAVAILABLE'; END IF;
  IF EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid()) THEN RETURN true; END IF;
  IF p_name IS NULL OR char_length(btrim(p_name)) NOT BETWEEN 1 AND 60 THEN RAISE EXCEPTION 'DISPLAY_NAME_REQUIRED'; END IF;
  INSERT INTO public.profiles(id, display_name) VALUES (auth.uid(), btrim(p_name)) ON CONFLICT (id) DO NOTHING;
  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION public.claim_couple_invitation(p_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE i public.couple_invitations%ROWTYPE; u uuid := auth.uid(); c uuid;
BEGIN
  IF NOT public.has_active_device_session(u) THEN RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED'; END IF;
  SELECT * INTO i FROM public.couple_invitations WHERE id = p_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'INVITE_UNAVAILABLE'; END IF;
  PERFORM 1 FROM public.profiles WHERE id IN (i.inviter_id, u) ORDER BY id FOR UPDATE;
  SELECT * INTO i FROM public.couple_invitations WHERE id = p_id FOR UPDATE;
  IF i.status = 'claimed' AND i.claimed_by = u THEN
    IF EXISTS (SELECT 1 FROM public.couple_members WHERE user_id = u AND couple_id = i.claimed_couple) THEN RETURN i.claimed_couple; END IF;
  END IF;
  IF public.inspect_couple_invitation(p_id) IS NULL THEN RAISE EXCEPTION 'INVITE_UNAVAILABLE'; END IF;
  INSERT INTO public.couples(status, intake_invitation_id) VALUES ('pending', i.id) RETURNING id INTO c;
  INSERT INTO public.couple_members(couple_id, user_id, seat) VALUES (c, i.inviter_id, 1), (c, u, 2);
  UPDATE public.couple_invitations SET status = 'claimed', claimed_by = u, claimed_couple = c, claimed_at = now() WHERE id = i.id;
  RETURN c;
END;
$$;

CREATE OR REPLACE FUNCTION public.confirm_pair_version(p_couple_id uuid, p_display_name text, p_accept boolean, p_version integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE c public.couples%ROWTYPE; u uuid := auth.uid(); v_count integer;
BEGIN
  IF NOT public.has_active_device_session(u) THEN RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.couple_members WHERE couple_id = p_couple_id AND user_id = u) THEN
    RAISE EXCEPTION 'NOT_A_COUPLE_MEMBER';
  END IF;
  SELECT * INTO c FROM public.couples WHERE id = p_couple_id FOR UPDATE;
  IF c.pair_version <> p_version THEN RAISE EXCEPTION 'STALE_PAIR_VERSION'; END IF;
  IF c.status = 'active' THEN
    IF p_accept IS NOT TRUE THEN RAISE EXCEPTION 'PAIR_ALREADY_ACTIVE'; END IF;
    RETURN jsonb_build_object('couple_id',c.id,'status','active','pair_version',c.pair_version);
  END IF;
  IF c.status = 'pending' AND EXISTS (SELECT 1 FROM public.couple_members WHERE couple_id = c.id AND rejected_at IS NOT NULL) THEN
    RAISE EXCEPTION 'PAIR_ALREADY_DECLINED';
  END IF;
  IF c.status = 'disconnected' AND EXISTS (SELECT 1 FROM public.couple_members WHERE couple_id = c.id AND rejected_at IS NOT NULL) THEN
    -- Starting a new reconnect round clears both prior decisions in one transaction.
    IF p_accept IS NOT TRUE THEN RETURN jsonb_build_object('status','disconnected'); END IF;
    UPDATE public.couple_members SET confirmed_at = NULL,rejected_at = NULL WHERE couple_id = c.id;
  END IF;
  IF p_accept IS NOT TRUE THEN
    UPDATE public.couple_members SET confirmed_at = NULL WHERE couple_id = c.id;
    UPDATE public.couple_members SET rejected_at = now() WHERE couple_id = c.id AND user_id = u;
    RETURN jsonb_build_object('couple_id',c.id,'status','rejected_by_self','pair_version',c.pair_version);
  END IF;
  IF char_length(btrim(p_display_name)) BETWEEN 1 AND 60 THEN
    UPDATE public.profiles SET display_name = btrim(p_display_name), updated_at = now() WHERE id = u;
  END IF;
  UPDATE public.couple_members SET confirmed_at = coalesce(confirmed_at, now()), rejected_at = NULL WHERE couple_id = c.id AND user_id = u;
  SELECT count(*) INTO v_count FROM public.couple_members WHERE couple_id = c.id AND confirmed_at IS NOT NULL AND rejected_at IS NULL;
  IF v_count = 2 THEN
    UPDATE public.couples SET status = 'active', pair_version = CASE WHEN status = 'disconnected' THEN pair_version + 1 ELSE pair_version END,
      updated_at = now() WHERE id = c.id RETURNING * INTO c;
  END IF;
  RETURN jsonb_build_object('couple_id',c.id,'status',c.status,'pair_version',c.pair_version,'confirmed_count',v_count);
END;
$$;

CREATE OR REPLACE FUNCTION public.confirm_pair(p_couple_id uuid, p_display_name text, p_accept boolean DEFAULT true)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT public.confirm_pair_version(p_couple_id,p_display_name,p_accept,(SELECT pair_version FROM public.couples WHERE id = p_couple_id));
$$;

CREATE OR REPLACE FUNCTION public.replace_device(p_device_identifier text, p_device_name text, p_confirm boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE u uuid := auth.uid(); previous public.device_sessions%ROWTYPE; session_uuid uuid;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED'; END IF;
  IF p_confirm IS NOT TRUE THEN RAISE EXCEPTION 'CONFIRMATION_REQUIRED'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  SELECT * INTO previous FROM public.device_sessions WHERE user_id = u AND is_active AND revoked_at IS NULL FOR UPDATE;
  IF previous.device_identifier = p_device_identifier THEN
    RETURN jsonb_build_object('status','active','device_session_id',previous.id);
  END IF;
  IF previous.id IS NOT NULL THEN
    UPDATE public.device_sessions SET is_active=false, revoked_at=now() WHERE id=previous.id;
    UPDATE public.push_tokens SET is_active=false, updated_at=now() WHERE user_id=u AND device_session_id=previous.id;
  END IF;
  INSERT INTO public.device_sessions(user_id,device_identifier,device_name) VALUES (u,p_device_identifier,p_device_name) RETURNING id INTO session_uuid;
  UPDATE public.device_sessions SET replaced_by=session_uuid WHERE id=previous.id;
  RETURN jsonb_build_object('status','replaced','device_session_id',session_uuid,'revoked_session_id',previous.id);
END;
$$;

CREATE OR REPLACE FUNCTION public.finish_couple_setup(p_couple_id uuid, p_version integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) OR public.active_pair_version(p_couple_id) <> p_version THEN
    RAISE EXCEPTION 'STALE_PAIR_VERSION';
  END IF;
  UPDATE public.couple_members SET setup_completed_version = p_version WHERE user_id = auth.uid() AND couple_id = p_couple_id;
  RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_invited_pair(p_couple_id uuid, p_version integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE c public.couples%ROWTYPE;
BEGIN
  IF NOT public.has_active_device_session(auth.uid()) THEN RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED'; END IF;
  SELECT * INTO c FROM public.couples WHERE id = p_couple_id FOR UPDATE;
  IF c.status IS DISTINCT FROM 'pending' OR c.pair_version <> p_version OR c.intake_invitation_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.couple_members WHERE couple_id = c.id AND user_id = auth.uid())
     OR NOT EXISTS (SELECT 1 FROM public.couple_members WHERE couple_id = c.id AND rejected_at IS NOT NULL)
  THEN RAISE EXCEPTION 'PAIR_CANNOT_BE_CANCELLED'; END IF;
  DELETE FROM public.couple_members WHERE couple_id = c.id;
  UPDATE public.couples SET status = 'disconnected', pair_version = pair_version + 1 WHERE id = c.id;
  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.onboarding_snapshot(), public.prepare_couple_invitation(text,uuid), public.revoke_couple_invitation(uuid),
  public.complete_invitation_email(uuid,boolean), public.invitation_auth_identity(uuid), public.inspect_couple_invitation(uuid),
  public.prepare_invited_profile(uuid,text), public.claim_couple_invitation(uuid), public.confirm_pair_version(uuid,text,boolean,integer),
  public.finish_couple_setup(uuid,integer), public.cancel_invited_pair(uuid,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.onboarding_snapshot(), public.prepare_couple_invitation(text,uuid), public.revoke_couple_invitation(uuid),
  public.inspect_couple_invitation(uuid), public.prepare_invited_profile(uuid,text), public.claim_couple_invitation(uuid),
  public.confirm_pair_version(uuid,text,boolean,integer), public.finish_couple_setup(uuid,integer), public.cancel_invited_pair(uuid,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_invitation_email(uuid,boolean), public.invitation_auth_identity(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.save_couple_setup_fields(p_couple_id uuid,p_version integer,p_expected jsonb,p_patch jsonb)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE c public.couples%ROWTYPE;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS'; END IF;
  SELECT * INTO c FROM public.couples WHERE id=p_couple_id FOR UPDATE;
  IF c.status<>'active' OR c.pair_version<>p_version THEN RAISE EXCEPTION 'STALE_PAIR_VERSION'; END IF;
  IF (p_patch ? 'name' AND c.relationship_name IS DISTINCT FROM p_expected->>'name')
     OR (p_patch ? 'label' AND c.day_counter_label IS DISTINCT FROM p_expected->>'label')
     OR (p_patch ? 'date' AND date_trunc('milliseconds',c.start_date) IS DISTINCT FROM nullif(p_expected->>'date','')::timestamptz) THEN
    RAISE EXCEPTION 'SETUP_CONFLICT';
  END IF;
  UPDATE public.couples SET relationship_name=coalesce(p_patch->>'name',relationship_name),
    day_counter_label=coalesce(p_patch->>'label',day_counter_label),
    start_date=CASE WHEN p_patch ? 'date' THEN nullif(p_patch->>'date','')::timestamptz ELSE start_date END,
    updated_at=now() WHERE id=c.id;
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION public.save_couple_setup_fields(uuid,integer,jsonb,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_couple_setup_fields(uuid,integer,jsonb,jsonb) TO authenticated;

-- Serialize initial registration and replacement for one account.
CREATE OR REPLACE FUNCTION public.register_or_verify_device(
  p_device_identifier TEXT,
  p_device_name TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_existing public.device_sessions%ROWTYPE;
  v_new_id UUID;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHENTICATED';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  SELECT * INTO v_existing
  FROM public.device_sessions
  WHERE user_id = v_uid
    AND is_active = true
    AND revoked_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    INSERT INTO public.device_sessions (user_id, device_identifier, device_name, is_active)
    VALUES (v_uid, p_device_identifier, p_device_name, true)
    RETURNING id INTO v_new_id;

    RETURN jsonb_build_object(
      'status', 'active',
      'device_session_id', v_new_id
    );
  END IF;

  IF v_existing.device_identifier = p_device_identifier THEN
    UPDATE public.device_sessions
    SET device_name = p_device_name, last_seen_at = now()
    WHERE id = v_existing.id;

    RETURN jsonb_build_object(
      'status', 'active',
      'device_session_id', v_existing.id
    );
  END IF;

  RETURN jsonb_build_object(
    'status', 'replacement_required',
    'existing_device_name', v_existing.device_name,
    'existing_last_seen_at', v_existing.last_seen_at
  );
END;
$$;

-- One valid transition out of active increments the pair version once.
CREATE OR REPLACE FUNCTION public.disconnect_pair(
  p_couple_id UUID,
  p_confirm BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_new_version INTEGER;
  v_status TEXT;
BEGIN
  IF v_uid IS NULL OR NOT public.has_active_device_session(v_uid) THEN
    RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED';
  END IF;
  IF COALESCE(p_confirm, false) = false THEN
    RAISE EXCEPTION 'CONFIRMATION_REQUIRED';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.couple_members
    WHERE couple_id = p_couple_id AND user_id = v_uid
  ) THEN
    RAISE EXCEPTION 'NOT_A_COUPLE_MEMBER';
  END IF;

  SELECT status, pair_version INTO v_status, v_new_version FROM public.couples WHERE id = p_couple_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'COUPLE_NOT_FOUND'; END IF;
  IF v_status = 'disconnected' THEN
    RETURN jsonb_build_object('couple_id', p_couple_id, 'status', 'disconnected', 'pair_version', v_new_version);
  END IF;

  UPDATE public.couples
  SET status = 'disconnected',
      pair_version = pair_version + 1,
      updated_at = now()
  WHERE id = p_couple_id
  RETURNING pair_version INTO v_new_version;

  -- Reset confirmations so any future re-link requires explicit dual confirmation under new pair_version
  UPDATE public.couple_members
  SET confirmed_at = NULL
  WHERE couple_id = p_couple_id;

  -- Dynamically clean downstream tables if created (safe across migration order)
  IF to_regclass('public.sharing_settings') IS NOT NULL THEN
    EXECUTE 'UPDATE public.sharing_settings SET location_mode = ''private'', share_battery = false, share_charging = false, share_activity = false, share_last_active = false, updated_at = now() WHERE couple_id = $1'
      USING p_couple_id;
  END IF;
  IF to_regclass('public.location_grants') IS NOT NULL THEN
    EXECUTE 'UPDATE public.location_grants SET mode = ''private'', grant_version = grant_version + 1, live_expires_at = NULL, revoked_at = now(), updated_at = now() WHERE couple_id = $1'
      USING p_couple_id;
  END IF;
  IF to_regclass('public.latest_locations') IS NOT NULL THEN
    EXECUTE 'DELETE FROM public.latest_locations WHERE couple_id = $1'
      USING p_couple_id;
  END IF;
  IF to_regclass('public.scheduled_deliveries') IS NOT NULL THEN
    EXECUTE 'UPDATE public.scheduled_deliveries SET status = ''cancelled'', updated_at = now() WHERE couple_id = $1 AND status IN (''pending'', ''leased'')'
      USING p_couple_id;
  END IF;
  IF to_regclass('public.notification_outbox') IS NOT NULL THEN
    EXECUTE 'UPDATE public.notification_outbox SET status = ''cancelled'', updated_at = now() WHERE couple_id = $1 AND status IN (''pending'', ''leased'')'
      USING p_couple_id;
  END IF;

  RETURN jsonb_build_object(
    'couple_id', p_couple_id,
    'status', 'disconnected',
    'pair_version', v_new_version
  );
END;
$$;
