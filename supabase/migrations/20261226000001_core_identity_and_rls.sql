-- T01: Core Identity, Couple Pairing (2 fixed seats), Single Primary Device Sessions, Push Tokens & Strict RLS
-- Requires PostgreSQL 15+ and pgcrypto extension.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Profiles
CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name TEXT NOT NULL CHECK (char_length(trim(display_name)) BETWEEN 1 AND 60),
  avatar_media_id UUID,
  birthday DATE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 2. Couples (exactly one active link version per couple lifecycle)
CREATE TABLE IF NOT EXISTS public.couples (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'active', 'disconnected')),
  pair_version INTEGER NOT NULL DEFAULT 1 CHECK (pair_version >= 1),
  relationship_name TEXT NOT NULL DEFAULT 'Hai đứa mình' CHECK (char_length(trim(relationship_name)) BETWEEN 1 AND 80),
  cover_media_id UUID,
  start_date DATE,
  timezone TEXT NOT NULL DEFAULT 'Asia/Ho_Chi_Minh',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Fixed 2-seat couple membership (no 3rd party possible at DB level)
CREATE TABLE IF NOT EXISTS public.couple_members (
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  seat SMALLINT NOT NULL CHECK (seat IN (1, 2)),
  confirmed_at TIMESTAMPTZ,
  rejected_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (couple_id, user_id),
  UNIQUE (couple_id, seat),
  UNIQUE (user_id)
);

CREATE INDEX IF NOT EXISTS idx_couple_members_user ON public.couple_members(user_id);

-- 4. Single primary iPhone session per user
CREATE TABLE IF NOT EXISTS public.device_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  device_identifier TEXT NOT NULL CHECK (char_length(device_identifier) BETWEEN 6 AND 128),
  device_name TEXT NOT NULL CHECK (char_length(trim(device_name)) BETWEEN 1 AND 80),
  is_active BOOLEAN NOT NULL DEFAULT true,
  replaced_by UUID REFERENCES public.device_sessions(id),
  revoked_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- At most ONE active primary device per user enforced by DB
CREATE UNIQUE INDEX IF NOT EXISTS uq_device_sessions_one_active_per_user
  ON public.device_sessions(user_id)
  WHERE is_active = true AND revoked_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_device_sessions_user_active
  ON public.device_sessions(user_id, id)
  WHERE is_active = true AND revoked_at IS NULL;

-- 5. APNs Push Tokens scoped to environment, account, and active device session
CREATE TABLE IF NOT EXISTS public.push_tokens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  device_session_id UUID NOT NULL REFERENCES public.device_sessions(id) ON DELETE CASCADE,
  environment TEXT NOT NULL CHECK (environment IN ('development', 'production')),
  token TEXT NOT NULL CHECK (char_length(token) BETWEEN 32 AND 256),
  is_active BOOLEAN NOT NULL DEFAULT true,
  failure_count SMALLINT NOT NULL DEFAULT 0 CHECK (failure_count >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (environment, token)
);

CREATE INDEX IF NOT EXISTS idx_push_tokens_active_user
  ON public.push_tokens(user_id, device_session_id)
  WHERE is_active = true;

-- ============================================================================
-- Security Helper Functions (SECURITY DEFINER with safe search_path)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.current_device_session_id()
RETURNS UUID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_raw TEXT;
  v_headers JSONB;
BEGIN
  -- 1. Explicit transaction GUC (used by tests and internal calls)
  v_raw := NULLIF(current_setting('app.device_session_id', true), '');
  IF v_raw IS NULL THEN
    -- 2. PostgREST HTTP header: x-ustwo-device-session
    v_raw := NULLIF(current_setting('request.headers', true), '');
    IF v_raw IS NOT NULL THEN
      BEGIN
        v_headers := v_raw::jsonb;
        v_raw := NULLIF(v_headers ->> 'x-ustwo-device-session', '');
      EXCEPTION WHEN OTHERS THEN
        v_raw := NULL;
      END;
    END IF;
  END IF;

  IF v_raw IS NULL THEN
    RETURN NULL;
  END IF;

  BEGIN
    RETURN v_raw::uuid;
  EXCEPTION WHEN OTHERS THEN
    RETURN NULL;
  END;
END;
$$;

CREATE OR REPLACE FUNCTION public.has_active_device_session(p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.device_sessions ds
    WHERE ds.id = public.current_device_session_id()
      AND ds.user_id = p_user_id
      AND ds.is_active = true
      AND ds.revoked_at IS NULL
  );
$$;

CREATE OR REPLACE FUNCTION public.is_active_couple_member(p_couple_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT auth.uid() IS NOT NULL
    AND public.has_active_device_session(auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.couples c
      JOIN public.couple_members cm_self
        ON cm_self.couple_id = c.id
       AND cm_self.user_id = auth.uid()
       AND cm_self.confirmed_at IS NOT NULL
       AND cm_self.rejected_at IS NULL
      JOIN public.couple_members cm_other
        ON cm_other.couple_id = c.id
       AND cm_other.user_id <> auth.uid()
       AND cm_other.confirmed_at IS NOT NULL
       AND cm_other.rejected_at IS NULL
      WHERE c.id = p_couple_id
        AND c.status = 'active'
    );
$$;

CREATE OR REPLACE FUNCTION public.active_couple_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT cm.couple_id
  FROM public.couple_members cm
  WHERE cm.user_id = auth.uid()
    AND public.is_active_couple_member(cm.couple_id)
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.active_partner_id(p_couple_id UUID)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT cm.user_id
  FROM public.couple_members cm
  WHERE cm.couple_id = p_couple_id
    AND cm.user_id <> auth.uid()
    AND public.is_active_couple_member(p_couple_id)
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.active_pair_version(p_couple_id UUID)
RETURNS INTEGER
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT c.pair_version
  FROM public.couples c
  WHERE c.id = p_couple_id
    AND c.status = 'active';
$$;

-- ============================================================================
-- Enable Row Level Security (Default Deny)
-- ============================================================================
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.couples ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.couple_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.device_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.push_tokens ENABLE ROW LEVEL SECURITY;

-- Profiles: owner always sees own profile; active partner sees partner profile only when both confirmed & active device
CREATE POLICY profiles_select_self ON public.profiles
  FOR SELECT TO authenticated
  USING (id = auth.uid());

CREATE POLICY profiles_select_active_partner ON public.profiles
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.couple_members cm
      WHERE cm.user_id = public.profiles.id
        AND public.is_active_couple_member(cm.couple_id)
    )
  );

CREATE POLICY profiles_update_self ON public.profiles
  FOR UPDATE TO authenticated
  USING (id = auth.uid() AND public.has_active_device_session(auth.uid()))
  WITH CHECK (id = auth.uid() AND public.has_active_device_session(auth.uid()));

-- Couples: member sees pending/active/disconnected metadata of their own couple ONLY if they belong to it;
-- shared fields only mutable when active couple member
CREATE POLICY couples_select_member ON public.couples
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.couple_members cm
      WHERE cm.couple_id = public.couples.id
        AND cm.user_id = auth.uid()
    )
    AND (
      status = 'pending'
      OR public.has_active_device_session(auth.uid())
    )
  );

CREATE POLICY couples_update_active_member ON public.couples
  FOR UPDATE TO authenticated
  USING (public.is_active_couple_member(id))
  WITH CHECK (public.is_active_couple_member(id) AND status = 'active');

-- Couple members: can view own membership; can view partner membership only after pair is active (or basic pending status via RPC)
CREATE POLICY couple_members_select_self ON public.couple_members
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY couple_members_select_active_partner ON public.couple_members
  FOR SELECT TO authenticated
  USING (public.is_active_couple_member(couple_id));

-- Device sessions: strict owner read only (mutations via RPC)
CREATE POLICY device_sessions_select_self ON public.device_sessions
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

-- Push tokens: strict owner read/write only on their active device session
CREATE POLICY push_tokens_select_self ON public.push_tokens
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() AND public.has_active_device_session(auth.uid()));

CREATE POLICY push_tokens_upsert_self ON public.push_tokens
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND device_session_id = public.current_device_session_id()
    AND public.has_active_device_session(auth.uid())
  );

CREATE POLICY push_tokens_update_self ON public.push_tokens
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid() AND public.has_active_device_session(auth.uid()))
  WITH CHECK (user_id = auth.uid() AND device_session_id = public.current_device_session_id());

-- ============================================================================
-- Core Identity & Pairing RPCs
-- ============================================================================

-- Admin-only provisioning RPC (only service_role may execute)
CREATE OR REPLACE FUNCTION public.admin_provision_couple(
  p_user_a UUID,
  p_name_a TEXT,
  p_user_b UUID,
  p_name_b TEXT,
  p_couple_name TEXT DEFAULT 'Hai đứa mình',
  p_timezone TEXT DEFAULT 'Asia/Ho_Chi_Minh'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_couple_id UUID;
BEGIN
  IF p_user_a = p_user_b THEN
    RAISE EXCEPTION 'USER_A_AND_B_MUST_DIFFER';
  END IF;

  INSERT INTO public.profiles (id, display_name)
  VALUES (p_user_a, p_name_a)
  ON CONFLICT (id) DO UPDATE SET display_name = EXCLUDED.display_name, updated_at = now();

  INSERT INTO public.profiles (id, display_name)
  VALUES (p_user_b, p_name_b)
  ON CONFLICT (id) DO UPDATE SET display_name = EXCLUDED.display_name, updated_at = now();

  SELECT cm.couple_id INTO v_couple_id
  FROM public.couple_members cm
  WHERE cm.user_id IN (p_user_a, p_user_b)
  LIMIT 1;

  IF v_couple_id IS NULL THEN
    INSERT INTO public.couples (status, relationship_name, timezone)
    VALUES ('pending', p_couple_name, p_timezone)
    RETURNING id INTO v_couple_id;

    INSERT INTO public.couple_members (couple_id, user_id, seat)
    VALUES (v_couple_id, p_user_a, 1), (v_couple_id, p_user_b, 2);
  END IF;

  RETURN jsonb_build_object(
    'couple_id', v_couple_id,
    'status', (SELECT status FROM public.couples WHERE id = v_couple_id)
  );
END;
$$;

-- Register initial primary device or signal replacement needed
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

-- Atomic primary iPhone replacement: revokes old session & push tokens immediately
CREATE OR REPLACE FUNCTION public.replace_device(
  p_device_identifier TEXT,
  p_device_name TEXT,
  p_confirm BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_old_id UUID;
  v_new_id UUID;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHENTICATED';
  END IF;
  IF COALESCE(p_confirm, false) = false THEN
    RAISE EXCEPTION 'CONFIRMATION_REQUIRED';
  END IF;

  SELECT id INTO v_old_id
  FROM public.device_sessions
  WHERE user_id = v_uid
    AND is_active = true
    AND revoked_at IS NULL
  FOR UPDATE;

  IF v_old_id IS NOT NULL THEN
    UPDATE public.device_sessions
    SET is_active = false, revoked_at = now()
    WHERE id = v_old_id;

    UPDATE public.push_tokens
    SET is_active = false, updated_at = now()
    WHERE user_id = v_uid AND device_session_id = v_old_id;
  END IF;

  INSERT INTO public.device_sessions (user_id, device_identifier, device_name, is_active)
  VALUES (v_uid, p_device_identifier, p_device_name, true)
  RETURNING id INTO v_new_id;

  IF v_old_id IS NOT NULL THEN
    UPDATE public.device_sessions
    SET replaced_by = v_new_id
    WHERE id = v_old_id;
  END IF;

  RETURN jsonb_build_object(
    'status', 'replaced',
    'device_session_id', v_new_id,
    'revoked_session_id', v_old_id
  );
END;
$$;

-- Revoke own device session (sign out)
CREATE OR REPLACE FUNCTION public.revoke_device(p_device_session_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_target UUID := COALESCE(p_device_session_id, public.current_device_session_id());
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHENTICATED';
  END IF;
  IF v_target IS NULL THEN
    RAISE EXCEPTION 'DEVICE_SESSION_REQUIRED';
  END IF;

  UPDATE public.device_sessions
  SET is_active = false, revoked_at = now()
  WHERE id = v_target AND user_id = v_uid AND is_active = true;

  UPDATE public.push_tokens
  SET is_active = false, updated_at = now()
  WHERE user_id = v_uid AND device_session_id = v_target;

  RETURN jsonb_build_object('status', 'revoked', 'device_session_id', v_target);
END;
$$;

-- Confirm or reject pairing (both seats must confirm before couple becomes active)
CREATE OR REPLACE FUNCTION public.confirm_pair(
  p_couple_id UUID,
  p_display_name TEXT,
  p_accept BOOLEAN DEFAULT true
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_couple public.couples%ROWTYPE;
  v_confirmed_count INTEGER;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHENTICATED';
  END IF;
  IF NOT public.has_active_device_session(v_uid) THEN
    RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED';
  END IF;

  SELECT * INTO v_couple
  FROM public.couples
  WHERE id = p_couple_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'COUPLE_NOT_FOUND';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.couple_members
    WHERE couple_id = p_couple_id AND user_id = v_uid
  ) THEN
    RAISE EXCEPTION 'NOT_A_COUPLE_MEMBER';
  END IF;

  IF p_display_name IS NOT NULL AND char_length(trim(p_display_name)) > 0 THEN
    UPDATE public.profiles
    SET display_name = trim(p_display_name), updated_at = now()
    WHERE id = v_uid;
  END IF;

  IF p_accept THEN
    UPDATE public.couple_members
    SET confirmed_at = COALESCE(confirmed_at, now()),
        rejected_at = NULL
    WHERE couple_id = p_couple_id AND user_id = v_uid;
  ELSE
    UPDATE public.couple_members
    SET confirmed_at = NULL,
        rejected_at = now()
    WHERE couple_id = p_couple_id AND user_id = v_uid;

    UPDATE public.couples
    SET status = 'pending', updated_at = now()
    WHERE id = p_couple_id AND status <> 'disconnected';

    RETURN jsonb_build_object('couple_id', p_couple_id, 'status', 'rejected_by_self', 'pair_version', v_couple.pair_version);
  END IF;

  SELECT COUNT(*) INTO v_confirmed_count
  FROM public.couple_members
  WHERE couple_id = p_couple_id
    AND confirmed_at IS NOT NULL
    AND rejected_at IS NULL;

  IF v_confirmed_count = 2 THEN
    UPDATE public.couples
    SET status = 'active',
        pair_version = CASE WHEN status = 'disconnected' THEN pair_version + 1 ELSE pair_version END,
        updated_at = now()
    WHERE id = p_couple_id
    RETURNING * INTO v_couple;
  END IF;

  RETURN jsonb_build_object(
    'couple_id', v_couple.id,
    'status', v_couple.status,
    'pair_version', v_couple.pair_version,
    'confirmed_count', v_confirmed_count
  );
END;
$$;

-- Disconnect pair: increments pair_version, revokes live access & pending deliveries, preserves historical records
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

-- Restrict RPC permissions
REVOKE ALL ON FUNCTION public.admin_provision_couple(UUID, TEXT, UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_provision_couple(UUID, TEXT, UUID, TEXT, TEXT, TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.register_or_verify_device(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_or_verify_device(TEXT, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.replace_device(TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.replace_device(TEXT, TEXT, BOOLEAN) TO authenticated;

REVOKE ALL ON FUNCTION public.revoke_device(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_device(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.confirm_pair(UUID, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirm_pair(UUID, TEXT, BOOLEAN) TO authenticated;

REVOKE ALL ON FUNCTION public.disconnect_pair(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.disconnect_pair(UUID, BOOLEAN) TO authenticated;
