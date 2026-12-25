-- T01: Privacy Controls, Profile Fields (Shared vs Private), Viewer Overrides, and Owner-Only Private Notes

CREATE TABLE IF NOT EXISTS public.sharing_settings (
  user_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  location_mode TEXT NOT NULL DEFAULT 'private' CHECK (location_mode IN ('private', 'smart', 'battery_saver', 'live')),
  location_precision TEXT NOT NULL DEFAULT 'approximate' CHECK (location_precision IN ('precise', 'approximate')),
  share_battery BOOLEAN NOT NULL DEFAULT false,
  share_charging BOOLEAN NOT NULL DEFAULT false,
  share_activity BOOLEAN NOT NULL DEFAULT false,
  share_last_active BOOLEAN NOT NULL DEFAULT false,
  share_read_receipts BOOLEAN NOT NULL DEFAULT true,
  allow_widget_photos BOOLEAN NOT NULL DEFAULT true,
  notify_preview BOOLEAN NOT NULL DEFAULT false,
  quiet_hours_start TIME,
  quiet_hours_end TIME,
  muted_types TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.profile_fields (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  field_key TEXT NOT NULL CHECK (char_length(trim(field_key)) BETWEEN 1 AND 50),
  field_label TEXT NOT NULL CHECK (char_length(trim(field_label)) BETWEEN 1 AND 80),
  field_value TEXT NOT NULL DEFAULT '' CHECK (char_length(field_value) <= 500),
  is_shared BOOLEAN NOT NULL DEFAULT false,
  sort_order INTEGER NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (owner_id, field_key)
);

CREATE INDEX IF NOT EXISTS idx_profile_fields_owner_shared
  ON public.profile_fields(owner_id, is_shared);

-- Per-viewer overrides: nicknames, pronouns, theme accent, Home card order (only visible to viewer)
CREATE TABLE IF NOT EXISTS public.viewer_overrides (
  viewer_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  couple_id UUID NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  partner_nickname TEXT CHECK (partner_nickname IS NULL OR char_length(trim(partner_nickname)) <= 60),
  self_pronoun TEXT CHECK (self_pronoun IS NULL OR char_length(trim(self_pronoun)) <= 30),
  partner_pronoun TEXT CHECK (partner_pronoun IS NULL OR char_length(trim(partner_pronoun)) <= 30),
  partner_accent_hex TEXT CHECK (partner_accent_hex IS NULL OR partner_accent_hex ~ '^#[0-9A-Fa-f]{6}$'),
  custom_partner_avatar_media_id UUID,
  home_card_order TEXT[] NOT NULL DEFAULT ARRAY['moment', 'mini_map', 'memory', 'room'],
  hidden_home_cards TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  hide_v2_world BOOLEAN NOT NULL DEFAULT false,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- STRICT OWNER-ONLY PRIVATE NOTES (AC02: partner can NEVER read via REST, RPC, Realtime, search, or export)
CREATE TABLE IF NOT EXISTS public.private_notes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL CHECK (char_length(trim(title)) BETWEEN 1 AND 120),
  body TEXT NOT NULL DEFAULT '' CHECK (char_length(body) <= 10000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_private_notes_owner ON public.private_notes(owner_id, updated_at DESC);

-- Enable RLS
ALTER TABLE public.sharing_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profile_fields ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.viewer_overrides ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.private_notes ENABLE ROW LEVEL SECURITY;

-- sharing_settings policies: owner full control; partner read-only non-secret flags via active couple
CREATE POLICY sharing_settings_owner_all ON public.sharing_settings
  FOR ALL TO authenticated
  USING (user_id = auth.uid() AND public.has_active_device_session(auth.uid()))
  WITH CHECK (user_id = auth.uid() AND public.has_active_device_session(auth.uid()));

CREATE POLICY sharing_settings_partner_read ON public.sharing_settings
  FOR SELECT TO authenticated
  USING (public.is_active_couple_member(couple_id));

-- profile_fields policies: owner sees & edits all; partner sees ONLY is_shared = true
CREATE POLICY profile_fields_owner_all ON public.profile_fields
  FOR ALL TO authenticated
  USING (owner_id = auth.uid() AND public.has_active_device_session(auth.uid()))
  WITH CHECK (owner_id = auth.uid() AND public.has_active_device_session(auth.uid()));

CREATE POLICY profile_fields_partner_shared_only ON public.profile_fields
  FOR SELECT TO authenticated
  USING (
    is_shared = true
    AND public.is_active_couple_member(couple_id)
  );

-- viewer_overrides policies: strictly viewer_id only
CREATE POLICY viewer_overrides_owner_only ON public.viewer_overrides
  FOR ALL TO authenticated
  USING (viewer_id = auth.uid() AND public.has_active_device_session(auth.uid()))
  WITH CHECK (viewer_id = auth.uid() AND public.has_active_device_session(auth.uid()));

-- private_notes policies: strictly owner_id only (NO partner policy exists)
CREATE POLICY private_notes_owner_only ON public.private_notes
  FOR ALL TO authenticated
  USING (owner_id = auth.uid() AND public.has_active_device_session(auth.uid()))
  WITH CHECK (owner_id = auth.uid() AND public.has_active_device_session(auth.uid()));

-- Safe RPC projection for partner profile (never touches private_notes or unshared profile_fields)
CREATE OR REPLACE FUNCTION public.get_partner_profile(p_couple_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_partner_id UUID;
  v_profile RECORD;
  v_fields JSONB;
BEGIN
  IF NOT public.is_active_couple_member(p_couple_id) THEN
    RAISE EXCEPTION 'FORBIDDEN_COUPLE_ACCESS';
  END IF;

  v_partner_id := public.active_partner_id(p_couple_id);

  SELECT id, display_name, avatar_media_id, birthday
  INTO v_profile
  FROM public.profiles
  WHERE id = v_partner_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'field_key', pf.field_key,
        'field_label', pf.field_label,
        'field_value', pf.field_value,
        'sort_order', pf.sort_order
      ) ORDER BY pf.sort_order, pf.field_key
    ),
    '[]'::jsonb
  )
  INTO v_fields
  FROM public.profile_fields pf
  WHERE pf.owner_id = v_partner_id
    AND pf.couple_id = p_couple_id
    AND pf.is_shared = true;

  RETURN jsonb_build_object(
    'id', v_profile.id,
    'display_name', v_profile.display_name,
    'avatar_media_id', v_profile.avatar_media_id,
    'birthday', v_profile.birthday,
    'shared_fields', v_fields
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_profile(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_profile(UUID) TO authenticated;
