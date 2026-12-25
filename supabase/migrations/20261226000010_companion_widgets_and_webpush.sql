-- T03 / Section 5.5: Companion Pairings (WidgetKit, Scriptable, UsTwo Notify), Scoped Widget Grants,
-- Web Push Subscriptions (VAPID), Notification Preferences & Single-Channel Delivery Tracking (HY01-HY12)

CREATE TABLE IF NOT EXISTS public.companion_pairings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  purpose TEXT NOT NULL CHECK (purpose IN ('widgetkit', 'scriptable', 'notify')),
  short_code TEXT NOT NULL UNIQUE CHECK (char_length(short_code) BETWEEN 6 AND 12),
  secret_hash TEXT NOT NULL,
  device_label TEXT NOT NULL DEFAULT 'iPhone' CHECK (char_length(trim(device_label)) BETWEEN 1 AND 80),
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'claimed', 'expired', 'revoked')),
  user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID REFERENCES public.couples(id) ON DELETE CASCADE,
  device_session_id UUID REFERENCES public.device_sessions(id) ON DELETE CASCADE,
  attempt_count SMALLINT NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (now() + interval '5 minutes'),
  approved_at TIMESTAMPTZ,
  claimed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_companion_pairings_code ON public.companion_pairings(short_code, status);

CREATE TABLE IF NOT EXISTS public.widget_grants (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  device_session_id UUID NOT NULL REFERENCES public.device_sessions(id) ON DELETE CASCADE,
  companion_type TEXT NOT NULL CHECK (companion_type IN ('widgetkit', 'scriptable', 'notify')),
  device_label TEXT NOT NULL DEFAULT 'iPhone',
  token_hash TEXT NOT NULL UNIQUE,
  allow_caption BOOLEAN NOT NULL DEFAULT true,
  allow_extras BOOLEAN NOT NULL DEFAULT false,
  is_active BOOLEAN NOT NULL DEFAULT true,
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (now() + interval '90 days'),
  last_used_at TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_widget_grants_user_active
  ON public.widget_grants(user_id, companion_type)
  WHERE is_active = true AND revoked_at IS NULL;

-- Server-only Web Push subscriptions (p256dh & auth_key NEVER readable by clients)
CREATE TABLE IF NOT EXISTS public.web_push_subscriptions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  pair_version INTEGER NOT NULL,
  device_session_id UUID NOT NULL REFERENCES public.device_sessions(id) ON DELETE CASCADE,
  grant_id UUID NOT NULL REFERENCES public.widget_grants(id) ON DELETE CASCADE,
  endpoint TEXT NOT NULL UNIQUE CHECK (endpoint LIKE 'https://%'),
  p256dh TEXT NOT NULL CHECK (char_length(p256dh) BETWEEN 20 AND 256),
  auth_key TEXT NOT NULL CHECK (char_length(auth_key) BETWEEN 12 AND 128),
  is_active BOOLEAN NOT NULL DEFAULT true,
  failure_count SMALLINT NOT NULL DEFAULT 0,
  last_error TEXT,
  revoked_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_web_push_active_user
  ON public.web_push_subscriptions(user_id, device_session_id)
  WHERE is_active = true AND revoked_at IS NULL;

CREATE TABLE IF NOT EXISTS public.notification_preferences (
  user_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  preferred_channel TEXT NOT NULL DEFAULT 'web_push' CHECK (preferred_channel IN ('web_push', 'apns', 'none')),
  notify_messages BOOLEAN NOT NULL DEFAULT true,
  notify_moments BOOLEAN NOT NULL DEFAULT true,
  notify_touches BOOLEAN NOT NULL DEFAULT true,
  notify_letters BOOLEAN NOT NULL DEFAULT true,
  notify_milestones BOOLEAN NOT NULL DEFAULT true,
  notify_status BOOLEAN NOT NULL DEFAULT false,
  notify_places BOOLEAN NOT NULL DEFAULT true,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Single-channel delivery ledger: UNIQUE(logical_event_id, recipient_id) prevents sending APNs + Web Push simultaneously (HY10)
CREATE TABLE IF NOT EXISTS public.notification_deliveries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  outbox_id UUID REFERENCES public.notification_outbox(id) ON DELETE CASCADE,
  logical_event_id TEXT NOT NULL,
  recipient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  channel TEXT NOT NULL CHECK (channel IN ('web_push', 'apns')),
  status TEXT NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'accepted', 'failed', 'opened')),
  http_status INTEGER,
  error_code TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (logical_event_id, recipient_id)
);

-- Enable RLS (Default Deny)
ALTER TABLE public.companion_pairings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.widget_grants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.web_push_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_deliveries ENABLE ROW LEVEL SECURITY;

-- Owner can view own active widget_grants (token_hash hidden via RPC)
CREATE POLICY widget_grants_owner_select ON public.widget_grants
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() AND public.has_active_device_session(auth.uid()));

CREATE POLICY notification_preferences_owner_all ON public.notification_preferences
  FOR ALL TO authenticated
  USING (user_id = auth.uid() AND public.has_active_device_session(auth.uid()))
  WITH CHECK (user_id = auth.uid() AND public.has_active_device_session(auth.uid()));

-- companion_pairings, web_push_subscriptions, notification_deliveries: strictly server/service_role only!
REVOKE ALL ON public.companion_pairings FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.web_push_subscriptions FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.notification_deliveries FROM PUBLIC, anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.widget_grants FROM authenticated;

-- ============================================================================
-- Companion Approval, Listing & Revocation RPCs (HY03, HY04, HY12)
-- ============================================================================

-- Native authenticated user approves a one-time short code generated by WidgetKit, Scriptable, or UsTwo Notify.
-- Does NOT create a second primary iPhone session or sign out the main IPA!
CREATE OR REPLACE FUNCTION public.approve_companion_pairing(
  p_short_code TEXT,
  p_expected_purpose TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_ds UUID := public.current_device_session_id();
  v_couple_id UUID := public.active_couple_id();
  v_row public.companion_pairings%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR NOT public.has_active_device_session(v_uid) THEN
    RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED';
  END IF;
  IF v_couple_id IS NULL THEN
    RAISE EXCEPTION 'ACTIVE_COUPLE_REQUIRED';
  END IF;

  SELECT * INTO v_row
  FROM public.companion_pairings
  WHERE short_code = upper(trim(p_short_code))
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PAIRING_CODE_NOT_FOUND';
  END IF;

  IF v_row.status <> 'pending' THEN
    RAISE EXCEPTION 'PAIRING_CODE_ALREADY_USED';
  END IF;

  IF now() > v_row.expires_at THEN
    UPDATE public.companion_pairings SET status = 'expired' WHERE id = v_row.id;
    RAISE EXCEPTION 'PAIRING_CODE_EXPIRED';
  END IF;

  IF v_row.attempt_count >= 5 THEN
    UPDATE public.companion_pairings SET status = 'revoked' WHERE id = v_row.id;
    RAISE EXCEPTION 'PAIRING_CODE_LOCKED';
  END IF;

  IF p_expected_purpose IS NOT NULL AND v_row.purpose <> p_expected_purpose THEN
    UPDATE public.companion_pairings SET attempt_count = attempt_count + 1 WHERE id = v_row.id;
    RAISE EXCEPTION 'PAIRING_PURPOSE_MISMATCH';
  END IF;

  UPDATE public.companion_pairings
  SET status = 'approved',
      user_id = v_uid,
      couple_id = v_couple_id,
      device_session_id = v_ds,
      approved_at = now()
  WHERE id = v_row.id;

  RETURN jsonb_build_object(
    'pairing_id', v_row.id,
    'purpose', v_row.purpose,
    'device_label', v_row.device_label,
    'status', 'approved'
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.list_companion_grants()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', g.id,
        'companion_type', g.companion_type,
        'device_label', g.device_label,
        'is_active', g.is_active,
        'allow_caption', g.allow_caption,
        'allow_extras', g.allow_extras,
        'last_used_at', g.last_used_at,
        'expires_at', g.expires_at,
        'created_at', g.created_at
      ) ORDER BY g.created_at DESC
    ),
    '[]'::jsonb
  )
  FROM public.widget_grants g
  WHERE g.user_id = auth.uid()
    AND g.is_active = true
    AND g.revoked_at IS NULL
    AND public.has_active_device_session(auth.uid());
$$;

CREATE OR REPLACE FUNCTION public.revoke_companion_grant(p_grant_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public.has_active_device_session(v_uid) THEN
    RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED';
  END IF;

  UPDATE public.widget_grants
  SET is_active = false, revoked_at = now()
  WHERE id = p_grant_id AND user_id = v_uid AND is_active = true;

  UPDATE public.web_push_subscriptions
  SET is_active = false, revoked_at = now(), updated_at = now()
  WHERE grant_id = p_grant_id AND user_id = v_uid;

  RETURN jsonb_build_object('grant_id', p_grant_id, 'revoked', true);
END;
$$;

-- Trigger: whenever a device_session is revoked/deactivated, cascade-revoke its companion grants & Web Push subscriptions (HY12)
CREATE OR REPLACE FUNCTION public.cascade_revoke_device_companions()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF (OLD.is_active = true AND NEW.is_active = false) OR (OLD.revoked_at IS NULL AND NEW.revoked_at IS NOT NULL) THEN
    UPDATE public.widget_grants
    SET is_active = false, revoked_at = now()
    WHERE device_session_id = NEW.id AND is_active = true;

    UPDATE public.web_push_subscriptions
    SET is_active = false, revoked_at = now(), updated_at = now()
    WHERE device_session_id = NEW.id AND is_active = true;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_cascade_revoke_device_companions ON public.device_sessions;
CREATE TRIGGER trg_cascade_revoke_device_companions
  AFTER UPDATE ON public.device_sessions
  FOR EACH ROW EXECUTE FUNCTION public.cascade_revoke_device_companions();

-- Trigger: whenever a couple is disconnected, revoke all companion grants & Web Push subscriptions for that couple (HY12/AC13)
CREATE OR REPLACE FUNCTION public.cascade_revoke_couple_companions()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.status = 'disconnected' AND OLD.status <> 'disconnected' THEN
    UPDATE public.widget_grants
    SET is_active = false, revoked_at = now()
    WHERE couple_id = NEW.id AND is_active = true;

    UPDATE public.web_push_subscriptions
    SET is_active = false, revoked_at = now(), updated_at = now()
    WHERE couple_id = NEW.id AND is_active = true;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_cascade_revoke_couple_companions ON public.couples;
CREATE TRIGGER trg_cascade_revoke_couple_companions
  AFTER UPDATE ON public.couples
  FOR EACH ROW EXECUTE FUNCTION public.cascade_revoke_couple_companions();

REVOKE ALL ON FUNCTION public.approve_companion_pairing(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_companion_pairing(TEXT, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.list_companion_grants() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_companion_grants() TO authenticated;

REVOKE ALL ON FUNCTION public.revoke_companion_grant(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_companion_grant(UUID) TO authenticated;
