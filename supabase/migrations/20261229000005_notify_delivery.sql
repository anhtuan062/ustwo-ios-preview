ALTER TABLE public.notification_preferences
  ADD COLUMN notify_fun boolean NOT NULL DEFAULT true,
  ADD COLUMN web_push_enabled boolean NOT NULL DEFAULT true,
  ADD COLUMN quiet_enabled boolean,
  ADD COLUMN quiet_start time,
  ADD COLUMN quiet_end time;
ALTER TABLE public.notification_outbox
  ADD COLUMN next_attempt_at timestamptz NOT NULL DEFAULT now(),
  ADD COLUMN target_grant_id uuid REFERENCES public.widget_grants(id);
ALTER TABLE public.notification_outbox DROP CONSTRAINT notification_outbox_event_type_check;
ALTER TABLE public.notification_outbox ADD CONSTRAINT notification_outbox_event_type_check CHECK (
  event_type IN ('message','moment','touch','miss_match','letter_due','duo_invite','place_event','game_turn','anniversary','test')
);
CREATE INDEX notification_outbox_run_at ON public.notification_outbox(next_attempt_at, created_at) WHERE status IN ('pending','leased');

CREATE TABLE IF NOT EXISTS public.notify_delivery_targets (
  delivery_id uuid NOT NULL REFERENCES public.notification_deliveries(id) ON DELETE CASCADE,
  target_id uuid NOT NULL,
  state text NOT NULL CHECK (state IN ('retry','accepted','gone','failed')),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(delivery_id, target_id)
);
ALTER TABLE public.notify_delivery_targets ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notify_delivery_targets FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.notify_delivery_targets TO service_role;

CREATE OR REPLACE FUNCTION public.resolve_notify_grant(p_hash text)
RETURNS SETOF public.widget_grants LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT w.* FROM public.widget_grants w
  JOIN public.device_sessions d ON d.id=w.device_session_id AND d.user_id=w.user_id AND d.is_active AND d.revoked_at IS NULL
  JOIN public.couples c ON c.id=w.couple_id AND c.pair_version=w.pair_version AND c.status='active'
  JOIN public.couple_members m ON m.couple_id=c.id AND m.user_id=w.user_id AND m.confirmed_at IS NOT NULL AND m.rejected_at IS NULL
  JOIN public.couple_members p ON p.couple_id=c.id AND p.user_id<>m.user_id AND p.confirmed_at IS NOT NULL AND p.rejected_at IS NULL
  WHERE w.token_hash=p_hash AND w.companion_type='notify' AND w.is_active AND w.revoked_at IS NULL AND w.expires_at>now();
$$;

CREATE OR REPLACE FUNCTION public.notify_subscription(p_hash text, p_action text, p_endpoint text DEFAULT NULL, p_key text DEFAULT NULL, p_auth text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE g public.widget_grants%ROWTYPE; target public.web_push_subscriptions%ROWTYPE; registered boolean;
BEGIN
  SELECT * INTO g FROM public.resolve_notify_grant(p_hash);
  IF NOT FOUND THEN RETURN jsonb_build_object('error','GRANT_INVALID_OR_REVOKED'); END IF;
  IF p_action = 'subscribe' THEN
    PERFORM 1 FROM public.widget_grants WHERE id=g.id AND is_active AND revoked_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error','GRANT_INVALID_OR_REVOKED'); END IF;
    INSERT INTO public.web_push_subscriptions AS old(user_id,couple_id,pair_version,device_session_id,grant_id,endpoint,p256dh,auth_key)
    VALUES(g.user_id,g.couple_id,g.pair_version,g.device_session_id,g.id,p_endpoint,p_key,p_auth)
    ON CONFLICT(endpoint) DO UPDATE SET couple_id=EXCLUDED.couple_id, pair_version=EXCLUDED.pair_version,
      device_session_id=EXCLUDED.device_session_id, grant_id=EXCLUDED.grant_id, p256dh=EXCLUDED.p256dh, auth_key=EXCLUDED.auth_key,
      is_active=true, revoked_at=NULL, failure_count=0,last_error=NULL,updated_at=now()
    WHERE old.user_id=EXCLUDED.user_id AND (old.grant_id=EXCLUDED.grant_id OR NOT old.is_active OR old.revoked_at IS NOT NULL)
    RETURNING * INTO target;
    IF NOT FOUND THEN RETURN jsonb_build_object('error','ENDPOINT_IN_USE'); END IF;
    UPDATE public.web_push_subscriptions SET is_active=false,revoked_at=now(),updated_at=now()
      WHERE grant_id=g.id AND id<>target.id AND is_active;
    UPDATE public.widget_grants SET last_used_at=now() WHERE id=g.id;
    RETURN jsonb_build_object('subscribed',true);
  ELSIF p_action = 'unsubscribe' THEN
    UPDATE public.web_push_subscriptions SET is_active=false,revoked_at=coalesce(revoked_at,now()),updated_at=now()
    WHERE grant_id=g.id AND (p_endpoint IS NULL OR endpoint=p_endpoint);
    IF p_endpoint IS NOT NULL AND NOT FOUND THEN RETURN jsonb_build_object('error','SUBSCRIPTION_NOT_FOUND'); END IF;
    RETURN jsonb_build_object('unsubscribed',true);
  END IF;
  SELECT EXISTS (SELECT 1 FROM public.web_push_subscriptions s WHERE s.grant_id=g.id AND s.couple_id=g.couple_id
    AND s.pair_version=g.pair_version AND s.device_session_id=g.device_session_id AND s.is_active AND s.revoked_at IS NULL
    AND (p_endpoint IS NULL OR s.endpoint=p_endpoint)) INTO registered;
  RETURN jsonb_build_object('registered',registered,'active_subscriptions',CASE WHEN registered THEN 1 ELSE 0 END,'grant_id',g.id,'last_used_at',g.last_used_at);
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_account_preferences(p_user uuid, p_couple uuid, p_patch jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE p public.notification_preferences%ROWTYPE; s public.sharing_settings%ROWTYPE; tz text; k text;
BEGIN
  SELECT timezone INTO tz FROM public.couples WHERE id=p_couple;
  SELECT * INTO s FROM public.sharing_settings WHERE user_id=p_user;
  IF p_patch IS NOT NULL THEN
    IF jsonb_typeof(p_patch)<>'object' THEN RAISE EXCEPTION 'INVALID_NOTIFY_PREFERENCES'; END IF;
    FOR k IN SELECT jsonb_object_keys(p_patch) LOOP
      IF k IN ('notify_messages','notify_moments','notify_letters','notify_places','notify_milestones','notify_fun','web_push_enabled','notify_preview','quiet_enabled') THEN
        IF jsonb_typeof(p_patch->k)<>'boolean' THEN RAISE EXCEPTION 'INVALID_NOTIFY_PREFERENCES'; END IF;
      ELSIF k IN ('quiet_start','quiet_end') THEN
        IF jsonb_typeof(p_patch->k)<>'string' OR p_patch->>k !~ '^(0[0-9]|1[0-9]|2[0-3]):[0-5][0-9]$' THEN RAISE EXCEPTION 'INVALID_NOTIFY_PREFERENCES'; END IF;
      ELSIF k = 'preferred_channel' THEN
        IF p_patch->>k IS NULL OR p_patch->>k NOT IN ('web_push','apns','none') THEN RAISE EXCEPTION 'INVALID_NOTIFY_PREFERENCES'; END IF;
      ELSIF k NOT IN ('notify_touches','notify_status') THEN
        RAISE EXCEPTION 'INVALID_NOTIFY_PREFERENCES';
      END IF;
    END LOOP;
    INSERT INTO public.notification_preferences(user_id,couple_id) VALUES (p_user,p_couple) ON CONFLICT DO NOTHING;
    UPDATE public.notification_preferences SET
      couple_id=p_couple, updated_at=now(), preferred_channel=coalesce(p_patch->>'preferred_channel',preferred_channel),
      notify_messages=coalesce((p_patch->>'notify_messages')::boolean,notify_messages),
      notify_moments=coalesce((p_patch->>'notify_moments')::boolean,notify_moments),
      notify_letters=coalesce((p_patch->>'notify_letters')::boolean,notify_letters),
      notify_places=coalesce((p_patch->>'notify_places')::boolean,notify_places),
      notify_milestones=coalesce((p_patch->>'notify_milestones')::boolean,notify_milestones),
      notify_fun=coalesce((p_patch->>'notify_fun')::boolean,notify_fun),
      web_push_enabled=coalesce((p_patch->>'web_push_enabled')::boolean,web_push_enabled),
      quiet_enabled=coalesce((p_patch->>'quiet_enabled')::boolean,quiet_enabled),
      quiet_start=coalesce((p_patch->>'quiet_start')::time,quiet_start),
      quiet_end=coalesce((p_patch->>'quiet_end')::time,quiet_end)
    WHERE user_id=p_user RETURNING * INTO p;
    IF p_patch ? 'notify_preview' THEN
      INSERT INTO public.sharing_settings(user_id,couple_id,notify_preview) VALUES (p_user,p_couple,(p_patch->>'notify_preview')::boolean)
      ON CONFLICT(user_id) DO UPDATE SET notify_preview=EXCLUDED.notify_preview
      RETURNING * INTO s;
    END IF;
  ELSE
    SELECT * INTO p FROM public.notification_preferences WHERE user_id=p_user;
  END IF;
  RETURN jsonb_build_object('preferred_channel',coalesce(p.preferred_channel,'web_push'),
    'web_push_enabled',coalesce(p.web_push_enabled,true),
    'notify_messages',coalesce(p.notify_messages,true),'notify_moments',coalesce(p.notify_moments,true),
    'notify_letters',coalesce(p.notify_letters,true),'notify_places',coalesce(p.notify_places,true),
    'notify_milestones',coalesce(p.notify_milestones,true),'notify_fun',coalesce(p.notify_fun,true),
    'notify_preview',coalesce(s.notify_preview,false),'muted_types',coalesce(s.muted_types,ARRAY[]::text[]),
    'quiet_enabled',coalesce(p.quiet_enabled,s.quiet_hours_start IS NOT NULL AND s.quiet_hours_end IS NOT NULL AND s.quiet_hours_start<>s.quiet_hours_end,false),
    'quiet_start',to_char(coalesce(p.quiet_start,s.quiet_hours_start,time '22:00'),'HH24:MI'),
    'quiet_end',to_char(coalesce(p.quiet_end,s.quiet_hours_end,time '07:00'),'HH24:MI'),
    'timezone',coalesce(tz,'Asia/Ho_Chi_Minh'));
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_preferences(p_patch jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE c uuid := public.active_couple_id();
BEGIN
  IF c IS NULL THEN RAISE EXCEPTION 'ACTIVE_DEVICE_SESSION_REQUIRED'; END IF;
  RETURN public.notify_account_preferences(auth.uid(),c,p_patch);
END;
$$;

CREATE OR REPLACE FUNCTION public.queue_notify_test(p_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE g public.widget_grants%ROWTYPE; outbox uuid;
BEGIN
  SELECT * INTO g FROM public.resolve_notify_grant(p_hash);
  IF NOT FOUND THEN RETURN jsonb_build_object('error','GRANT_INVALID_OR_REVOKED'); END IF;
  PERFORM 1 FROM public.widget_grants WHERE id=g.id AND is_active AND revoked_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('error','GRANT_INVALID_OR_REVOKED'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.web_push_subscriptions WHERE grant_id=g.id AND is_active AND revoked_at IS NULL) THEN
    RETURN jsonb_build_object('error','NOT_REGISTERED');
  END IF;
  IF NOT public.widget_rate_allowed('notify-test:'||g.id,30,1) THEN RETURN jsonb_build_object('error','RATE_LIMITED'); END IF;
  INSERT INTO public.notification_outbox(couple_id,pair_version,recipient_id,event_type,dedup_key,deep_link,discreet_body,target_grant_id,expires_at)
  VALUES(g.couple_id,g.pair_version,g.user_id,'test','self-test:'||gen_random_uuid(),'ustwo://home','Thông báo thử',g.id,now()+interval '5 minutes')
  RETURNING id INTO outbox;
  RETURN jsonb_build_object('queued',true,'outbox_id',outbox);
END;
$$;

CREATE OR REPLACE FUNCTION public.lease_notify_queue(p_couple uuid DEFAULT NULL, p_id uuid DEFAULT NULL)
RETURNS SETOF public.notification_outbox LANGUAGE sql SECURITY DEFINER SET search_path = public, pg_temp AS $$
  WITH picked AS (
    SELECT id FROM public.notification_outbox
    WHERE (p_couple IS NULL OR couple_id=p_couple) AND (p_id IS NULL OR id=p_id)
      AND (status='pending' OR (status='leased' AND leased_until<=now())) AND next_attempt_at<=now()
      AND expires_at>now() AND attempt_count<5
    ORDER BY next_attempt_at,id LIMIT 10 FOR UPDATE SKIP LOCKED
  )
  UPDATE public.notification_outbox o SET status='leased',leased_until=now()+interval '5 minutes',attempt_count=o.attempt_count+1,updated_at=now()
  FROM picked WHERE o.id=picked.id RETURNING o.*;
$$;

CREATE OR REPLACE FUNCTION public.notify_device_status()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',g.id,'registered', EXISTS (
    SELECT 1 FROM public.web_push_subscriptions s WHERE s.grant_id=g.id AND s.couple_id=g.couple_id
    AND s.pair_version=g.pair_version AND s.device_session_id=g.device_session_id AND s.is_active AND s.revoked_at IS NULL
  ))),'[]')
  FROM public.widget_grants g WHERE g.user_id=auth.uid() AND g.couple_id=public.active_couple_id()
    AND g.companion_type='notify' AND g.is_active AND g.revoked_at IS NULL AND g.expires_at>now();
$$;

REVOKE ALL ON FUNCTION public.resolve_notify_grant(text), public.notify_subscription(text,text,text,text,text),
  public.notify_account_preferences(uuid,uuid,jsonb), public.queue_notify_test(text), public.lease_notify_queue(uuid,uuid),
  public.notify_preferences(jsonb), public.notify_device_status() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_notify_grant(text), public.notify_subscription(text,text,text,text,text),
  public.notify_account_preferences(uuid,uuid,jsonb), public.queue_notify_test(text), public.lease_notify_queue(uuid,uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.notify_preferences(jsonb), public.notify_device_status() TO authenticated;

CREATE OR REPLACE FUNCTION public.enqueue_notify_event(p_couple uuid,p_actor uuid,p_event text,p_key text,p_link text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = public, pg_temp AS $$
  INSERT INTO public.notification_outbox(couple_id,pair_version,recipient_id,event_type,dedup_key,deep_link,discreet_body)
  SELECT c.id,c.pair_version,other.user_id,p_event,p_key,p_link,'Bạn có cập nhật mới'
  FROM public.couples c
  JOIN public.couple_members own ON own.couple_id=c.id AND own.user_id=p_actor AND own.confirmed_at IS NOT NULL AND own.rejected_at IS NULL
  JOIN public.couple_members other ON other.couple_id=c.id AND other.user_id<>p_actor AND other.confirmed_at IS NOT NULL AND other.rejected_at IS NULL
  WHERE c.id=p_couple AND c.status='active'
  ON CONFLICT (recipient_id,dedup_key) DO NOTHING;
$$;

CREATE OR REPLACE FUNCTION public.notify_activity_trigger()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF TG_TABLE_NAME='duo_sessions' THEN
    IF NEW.status='invited' THEN
      PERFORM public.enqueue_notify_event(NEW.couple_id,NEW.initiator_id,'duo_invite','duo:'||NEW.id,'ustwo://fun?ref='||NEW.id);
    END IF;
  ELSIF TG_TABLE_NAME='game_sessions' THEN
    IF NEW.status<>'active' THEN RETURN NEW; END IF;
    IF TG_OP='INSERT' THEN
      PERFORM public.enqueue_notify_event(NEW.couple_id,NEW.created_by,'game_turn','game:'||NEW.id||':start','ustwo://fun?ref='||NEW.id);
    ELSIF NEW.current_turn_user_id IS DISTINCT FROM OLD.current_turn_user_id
        AND NEW.current_turn_user_id IS DISTINCT FROM auth.uid() AND auth.uid() IS NOT NULL THEN
      PERFORM public.enqueue_notify_event(NEW.couple_id,auth.uid(),'game_turn','game:'||NEW.id||':'||NEW.round_number||':'||extract(epoch FROM NEW.updated_at),
        'ustwo://fun?ref='||NEW.id);
    END IF;
  ELSIF TG_TABLE_NAME='calendar_events' THEN
    IF NEW.starts_at>now()+interval '15 minutes' THEN
      PERFORM public.enqueue_notify_event(NEW.couple_id,NEW.created_by,'anniversary','calendar-new:'||NEW.id,'ustwo://calendar/'||NEW.id);
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER notify_duo_created AFTER INSERT ON public.duo_sessions FOR EACH ROW EXECUTE FUNCTION public.notify_activity_trigger();
CREATE TRIGGER notify_game_turn AFTER INSERT OR UPDATE OF current_turn_user_id ON public.game_sessions FOR EACH ROW EXECUTE FUNCTION public.notify_activity_trigger();
CREATE TRIGGER notify_calendar_created AFTER INSERT ON public.calendar_events FOR EACH ROW EXECUTE FUNCTION public.notify_activity_trigger();

-- A crossing is inferred only from two existing, precise fixes of the same
-- location grant. This does not request location or modify sharing settings.
CREATE OR REPLACE FUNCTION public.notify_place_crossing()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE place record;
BEGIN
  IF NEW.grant_version<>OLD.grant_version OR NEW.pair_version<>OLD.pair_version OR NEW.couple_id<>OLD.couple_id
      OR NEW.precision_level<>'precise' OR OLD.precision_level<>'precise'
      OR NEW.accuracy_meters NOT BETWEEN 0 AND 150 OR OLD.accuracy_meters NOT BETWEEN 0 AND 150
      OR NEW.measured_at<=OLD.measured_at OR OLD.measured_at<now()-interval '30 minutes'
      OR NEW.expires_at<=now() THEN RETURN NEW; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.location_grants g WHERE g.user_id=NEW.user_id AND g.couple_id=NEW.couple_id
    AND g.pair_version=NEW.pair_version AND g.grant_version=NEW.grant_version AND g.mode<>'private' AND g.revoked_at IS NULL
    AND (g.mode<>'live' OR g.live_expires_at>now())) THEN RETURN NEW; END IF;
  FOR place IN
    SELECT s.id,s.radius_meters,s.notify_on_arrive,s.notify_on_depart,
      public.widget_location_distance(OLD.latitude,OLD.longitude,s.latitude,s.longitude) AS previous,
      public.widget_location_distance(NEW.latitude,NEW.longitude,s.latitude,s.longitude) AS current
    FROM public.saved_places s WHERE s.owner_id=NEW.user_id AND s.couple_id=NEW.couple_id
      AND (s.notify_on_arrive OR s.notify_on_depart)
      AND (s.last_event_at IS NULL OR s.last_event_at+make_interval(secs=>s.cooldown_seconds)<=now())
    FOR UPDATE OF s
  LOOP
    IF (place.notify_on_arrive AND place.previous-OLD.accuracy_meters>place.radius_meters AND place.current+NEW.accuracy_meters<=place.radius_meters)
       OR (place.notify_on_depart AND place.previous+OLD.accuracy_meters<=place.radius_meters AND place.current-NEW.accuracy_meters>place.radius_meters) THEN
      UPDATE public.saved_places SET last_event_at=now() WHERE id=place.id;
      PERFORM public.enqueue_notify_event(NEW.couple_id,NEW.user_id,'place_event','place:'||place.id||':'||extract(epoch FROM NEW.measured_at),'ustwo://map');
    END IF;
  END LOOP;
  RETURN NEW;
END;
$$;
CREATE TRIGGER notify_place_update AFTER UPDATE OF measured_at ON public.latest_locations FOR EACH ROW EXECUTE FUNCTION public.notify_place_crossing();
REVOKE ALL ON FUNCTION public.enqueue_notify_event(uuid,uuid,text,text,text),public.notify_activity_trigger(),public.notify_place_crossing()
FROM PUBLIC,anon,authenticated;
