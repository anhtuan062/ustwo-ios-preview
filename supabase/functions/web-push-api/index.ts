// Edge Function: web-push-api (Section 5.5.4 / 5.5.5 / HY07-HY12)
// Manages VAPID public key, PushSubscription registration/unsubscription, preferences, status, and self-test
// using a scoped `notify` companion grant (NEVER grants chat read access or creates a 2nd primary session).

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import {
  buildDiscreetWebPushPayload,
  isValidPushEndpoint,
  redactPushSecrets,
} from "../_shared/webpush.ts";

async function sha256Hex(input: string): Promise<string> {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(input));
  return Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req: Request) => {
  const allowedOrigin = Deno.env.get("NOTIFY_ORIGIN") ?? "*";
  const corsHeaders = {
    "Access-Control-Allow-Origin": allowedOrigin,
    "Access-Control-Allow-Headers": "authorization, content-type",
    "Access-Control-Allow-Methods": "GET, POST, PUT, OPTIONS",
  };

  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }

  const url = new URL(req.url);
  const path = url.pathname.replace(/^.*\/web-push-api/, "") || "/";
  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const vapidPublicKey = Deno.env.get("VAPID_PUBLIC_KEY") ?? "";
  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  // Public non-secret VAPID public key for PushManager.subscribe()
  if (req.method === "GET" && path === "/vapid-public-key") {
    if (!vapidPublicKey) {
      return Response.json({ error: "VAPID_NOT_CONFIGURED" }, { status: 503, headers: corsHeaders });
    }
    return Response.json({ vapid_public_key: vapidPublicKey }, { status: 200, headers: corsHeaders });
  }

  // Authenticate strictly as a `notify` companion grant (cannot use widgetkit/scriptable token!)
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401, headers: corsHeaders });
  }
  const tokenHash = await sha256Hex(auth.slice(7).trim());
  const { data: grant } = await admin
    .from("widget_grants")
    .select("*, couples!inner(status, pair_version), device_sessions!inner(is_active, revoked_at)")
    .eq("token_hash", tokenHash)
    .eq("companion_type", "notify")
    .eq("is_active", true)
    .is("revoked_at", null)
    .maybeSingle();

  if (!grant || grant.couples.status !== "active" || !grant.device_sessions.is_active) {
    return Response.json({ error: "GRANT_INVALID_OR_REVOKED" }, { status: 401, headers: corsHeaders });
  }

  // POST /subscribe — save PushSubscription (endpoint + p256dh + auth)
  if (req.method === "POST" && path === "/subscribe") {
    const body = await req.json().catch(() => null);
    const endpoint = String(body?.endpoint ?? "");
    const p256dh = String(body?.keys?.p256dh ?? "");
    const authKey = String(body?.keys?.auth ?? "");

    if (!isValidPushEndpoint(endpoint) || p256dh.length < 20 || authKey.length < 12) {
      return Response.json({ error: "INVALID_PUSH_SUBSCRIPTION" }, { status: 400, headers: corsHeaders });
    }

    const { error } = await admin.from("web_push_subscriptions").upsert({
      user_id: grant.user_id,
      couple_id: grant.couple_id,
      pair_version: grant.pair_version,
      device_session_id: grant.device_session_id,
      grant_id: grant.id,
      endpoint,
      p256dh,
      auth_key: authKey,
      is_active: true,
      failure_count: 0,
      revoked_at: null,
      updated_at: new Date().toISOString(),
    }, { onConflict: "endpoint" });

    if (error) {
      return Response.json({ error: redactPushSecrets(error.message) }, { status: 500, headers: corsHeaders });
    }

    await admin.from("widget_grants").update({ last_used_at: new Date().toISOString() }).eq("id", grant.id);
    return Response.json({ subscribed: true, status: "registered" }, { status: 200, headers: corsHeaders });
  }

  // POST /unsubscribe — deactivate endpoint
  if (req.method === "POST" && path === "/unsubscribe") {
    const body = await req.json().catch(() => ({}));
    const endpoint = body?.endpoint ? String(body.endpoint) : null;
    let query = admin.from("web_push_subscriptions").update({
      is_active: false,
      revoked_at: new Date().toISOString(),
      updated_at: new Date().toISOString(),
    }).eq("grant_id", grant.id);
    if (endpoint) {
      query = query.eq("endpoint", endpoint);
    }
    await query;
    return Response.json({ unsubscribed: true }, { status: 200, headers: corsHeaders });
  }

  // POST /test-self — enqueue discreet test notification to self only
  if (req.method === "POST" && path === "/test-self") {
    const refId = crypto.randomUUID();
    const payload = buildDiscreetWebPushPayload({
      eventType: "message",
      opaqueRefId: refId,
      logicalEventId: `self-test:${refId}`,
      deepLink: "ustwo://home",
    });

    await admin.from("notification_outbox").insert({
      couple_id: grant.couple_id,
      pair_version: grant.pair_version,
      recipient_id: grant.user_id,
      event_type: "message",
      dedup_key: `self-test:${refId}`,
      deep_link: payload.deepLink,
      discreet_title: payload.title,
      discreet_body: "Thông báo thử từ UsTwo Notify đã sẵn sàng",
    });

    // Trigger immediate dispatch so self-test push arrives within seconds instead of waiting for cron
    let dispatched = false;
    if (supabaseUrl && serviceKey) {
      try {
        const dispatchRes = await fetch(`${supabaseUrl}/functions/v1/dispatch-notifications`, {
          method: "POST",
          headers: { Authorization: `Bearer ${serviceKey}` },
        });
        dispatched = dispatchRes.ok;
      } catch {
        dispatched = false;
      }
    }

    return Response.json({ queued: true, dispatched, state: dispatched ? "dispatched" : "queued_on_server" }, { status: 200, headers: corsHeaders });
  }

  // GET /status — returns non-secret registration & preference status
  if (req.method === "GET" && path === "/status") {
    const { data: subs } = await admin
      .from("web_push_subscriptions")
      .select("id, is_active, updated_at")
      .eq("grant_id", grant.id)
      .eq("is_active", true);

    const { data: prefs } = await admin
      .from("notification_preferences")
      .select("preferred_channel, notify_messages, notify_moments, notify_touches, notify_letters, notify_milestones, notify_status, notify_places")
      .eq("user_id", grant.user_id)
      .maybeSingle();

    return Response.json({
      grant_id: grant.id,
      active_subscriptions: (subs ?? []).length,
      last_used_at: grant.last_used_at,
      preferences: prefs ?? {
        preferred_channel: "web_push",
        notify_messages: true,
        notify_moments: true,
        notify_touches: true,
        notify_letters: true,
        notify_milestones: true,
        notify_status: false,
        notify_places: true,
      },
    }, { status: 200, headers: corsHeaders });
  }

  // PUT /preferences — update per-type notification switches
  if (req.method === "PUT" && path === "/preferences") {
    const body = await req.json().catch(() => ({}));
    await admin.from("notification_preferences").upsert({
      user_id: grant.user_id,
      couple_id: grant.couple_id,
      notify_messages: Boolean(body.notify_messages ?? true),
      notify_moments: Boolean(body.notify_moments ?? true),
      notify_touches: Boolean(body.notify_touches ?? true),
      notify_letters: Boolean(body.notify_letters ?? true),
      notify_milestones: Boolean(body.notify_milestones ?? true),
      notify_status: Boolean(body.notify_status ?? false),
      notify_places: Boolean(body.notify_places ?? true),
      updated_at: new Date().toISOString(),
    });
    return Response.json({ updated: true }, { status: 200, headers: corsHeaders });
  }

  return Response.json({ error: "NOT_FOUND" }, { status: 404, headers: corsHeaders });
});
