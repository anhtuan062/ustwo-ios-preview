// Edge Function: dispatch-notifications (Section 5.5.5 / HY10 / HY11 / HY12)
// Unified single-channel notification dispatcher using `notification_outbox` + `notification_deliveries`.
// Prefers Web Push (UsTwo Notify via VAPID) by default on free Apple accounts; uses optional Native APNs
// ONLY when enabled and verified — NEVER sends both channels for the same logical event!

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { buildDiscreetApnsPayload, shouldDeactivateApnsToken } from "../_shared/apns.ts";
import { isWithinQuietHours, redactSensitiveError } from "../_shared/validation.ts";
import {
  buildDiscreetWebPushPayload,
  classifyWebPushResponse,
  redactPushSecrets,
  selectDeliveryChannel,
} from "../_shared/webpush.ts";

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return new Response("Method Not Allowed", { status: 405 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const vapidPublic = Deno.env.get("VAPID_PUBLIC_KEY") ?? "";
  const vapidPrivate = Deno.env.get("VAPID_PRIVATE_KEY") ?? "";
  const vapidSubject = Deno.env.get("VAPID_SUBJECT") ?? "";
  const apnsKeyB64 = Deno.env.get("APNS_PRIVATE_KEY_P8_BASE64") ?? "";
  const apnsBundleId = Deno.env.get("APNS_BUNDLE_ID") ?? "";
  const apnsSandbox = (Deno.env.get("APNS_USE_SANDBOX") ?? "true") === "true";

  const supabase = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  // Authorize caller: service_role key OR valid authenticated user JWT (enables instant push dispatch on Free tier without cron)
  const authHeader = req.headers.get("Authorization") ?? "";
  const bearer = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";
  if (!bearer) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }
  if (bearer !== serviceKey) {
    const { data: userData, error: userErr } = await supabase.auth.getUser(bearer);
    if (userErr || !userData?.user) {
      return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
    }
  }
  const { data: leased, error: leaseErr } = await supabase.rpc("lease_notification_outbox", {
    p_limit: 25,
    p_lease_seconds: 60,
  });

  if (leaseErr) {
    return Response.json({ error: redactSensitiveError(leaseErr.message) }, { status: 500 });
  }

  let accepted = 0;
  let skipped = 0;
  let failed = 0;

  for (const item of leased ?? []) {
    // 1. Re-verify couple active & pair_version matches (AC13 / HY12)
    const { data: couple } = await supabase
      .from("couples")
      .select("status, pair_version, timezone")
      .eq("id", item.couple_id)
      .single();

    if (!couple || couple.status !== "active" || couple.pair_version !== item.pair_version) {
      await supabase.from("notification_outbox").update({ status: "cancelled" }).eq("id", item.id);
      skipped++;
      continue;
    }

    // 2. Quiet hours & preferences check
    const { data: settings } = await supabase
      .from("sharing_settings")
      .select("muted_types, quiet_hours_start, quiet_hours_end")
      .eq("user_id", item.recipient_id)
      .maybeSingle();

    const { data: prefs } = await supabase
      .from("notification_preferences")
      .select("*")
      .eq("user_id", item.recipient_id)
      .maybeSingle();

    if ((settings?.muted_types ?? []).includes(item.event_type)) {
      await supabase.from("notification_outbox").update({ status: "cancelled", last_error: "MUTED_BY_USER" }).eq("id", item.id);
      skipped++;
      continue;
    }

    const nowHHMM = new Date().toLocaleTimeString("en-GB", {
      timeZone: couple.timezone || "Asia/Ho_Chi_Minh",
      hour12: false,
      hour: "2-digit",
      minute: "2-digit",
    });
    if (isWithinQuietHours(nowHHMM, settings?.quiet_hours_start, settings?.quiet_hours_end)) {
      await supabase.from("notification_outbox").update({ status: "cancelled", last_error: "QUIET_HOURS" }).eq("id", item.id);
      skipped++;
      continue;
    }

    // 3. Look up active Web Push subscriptions & active APNs tokens bound to active device session
    const { data: webSubs } = await supabase
      .from("web_push_subscriptions")
      .select("id, endpoint, p256dh, auth_key, device_sessions!inner(is_active, revoked_at)")
      .eq("user_id", item.recipient_id)
      .eq("pair_version", couple.pair_version)
      .eq("is_active", true)
      .is("revoked_at", null)
      .eq("device_sessions.is_active", true)
      .is("device_sessions.revoked_at", null);

    const { data: apnsTokens } = await supabase
      .from("push_tokens")
      .select("id, token, environment, device_sessions!inner(is_active, revoked_at)")
      .eq("user_id", item.recipient_id)
      .eq("is_active", true)
      .eq("device_sessions.is_active", true)
      .is("device_sessions.revoked_at", null);

    const preferred = (prefs?.preferred_channel ?? "web_push") as "web_push" | "apns" | "none";
    const channel = selectDeliveryChannel({
      preferredChannel: preferred,
      hasActiveApnsToken: (apnsTokens ?? []).length > 0 && Boolean(apnsKeyB64 && apnsBundleId),
      hasActiveWebPushSub: (webSubs ?? []).length > 0 && Boolean(vapidPublic && vapidPrivate && vapidSubject),
    });

    if (channel === "none") {
      await supabase.from("notification_outbox").update({ status: "sent", last_error: "NO_ACTIVE_CHANNEL" }).eq("id", item.id);
      skipped++;
      continue;
    }

    // 4. Single-channel dedup ledger insert (HY10: guarantees 1 logical_event_id -> 1 channel)
    const { error: dedupErr } = await supabase.from("notification_deliveries").insert({
      outbox_id: item.id,
      logical_event_id: item.dedup_key,
      recipient_id: item.recipient_id,
      channel,
      status: "queued",
    });
    if (dedupErr) {
      // Already claimed/dispatched for this logical event
      await supabase.from("notification_outbox").update({ status: "sent" }).eq("id", item.id);
      skipped++;
      continue;
    }

    if (channel === "web_push") {
      const { default: webpush } = await import("npm:web-push@3.6.7");
      webpush.setVapidDetails(vapidSubject, vapidPublic, vapidPrivate);
      const payload = buildDiscreetWebPushPayload({
        eventType: item.event_type,
        opaqueRefId: item.id,
        logicalEventId: item.dedup_key,
        deepLink: item.deep_link,
      });

      let anyAccepted = false;
      for (const sub of webSubs ?? []) {
        try {
          const res = await webpush.sendNotification(
            { endpoint: sub.endpoint, keys: { p256dh: sub.p256dh, auth: sub.auth_key } },
            JSON.stringify(payload),
            { TTL: 3600 }
          );
          const classification = classifyWebPushResponse(res.statusCode ?? 201, null, item.attempt_count);
          if (classification.action === "accepted") anyAccepted = true;
          await supabase.from("delivery_attempts").insert({ outbox_id: item.id, http_status: res.statusCode ?? 201 });
        } catch (err: unknown) {
          const statusCode = Number((err as { statusCode?: number })?.statusCode ?? 500);
          const headers = (err as { headers?: Record<string, string> })?.headers ?? {};
          const classification = classifyWebPushResponse(statusCode, headers["retry-after"], item.attempt_count);
          if (classification.action === "deactivate") {
            await supabase.from("web_push_subscriptions").update({ is_active: false, revoked_at: new Date().toISOString(), last_error: `HTTP_${statusCode}` }).eq("id", sub.id);
          }
          await supabase.from("delivery_attempts").insert({
            outbox_id: item.id,
            http_status: statusCode,
            apns_reason: redactPushSecrets(String(err)),
          });
        }
      }

      if (anyAccepted) {
        await supabase.from("notification_deliveries").update({ status: "accepted", http_status: 201 }).eq("logical_event_id", item.dedup_key).eq("recipient_id", item.recipient_id);
        await supabase.from("notification_outbox").update({ status: "sent", last_error: null }).eq("id", item.id);
        accepted++;
      } else {
        const finalStatus = item.attempt_count >= 5 ? "failed" : "pending";
        await supabase.from("notification_deliveries").update({ status: "failed" }).eq("logical_event_id", item.dedup_key).eq("recipient_id", item.recipient_id);
        await supabase.from("notification_outbox").update({ status: finalStatus, last_error: "WEBPUSH_DELIVERY_FAILED" }).eq("id", item.id);
        failed++;
      }
    } else if (channel === "apns") {
      const payload = buildDiscreetApnsPayload(item, { muted: false });
      let anyAccepted = false;
      for (const tk of apnsTokens ?? []) {
        const host = apnsSandbox || tk.environment === "development"
          ? "https://api.sandbox.push.apple.com"
          : "https://api.push.apple.com";
        try {
          const res = await fetch(`${host}/3/device/${tk.token}`, {
            method: "POST",
            headers: { "apns-topic": apnsBundleId, "apns-push-type": "alert", "content-type": "application/json" },
            body: JSON.stringify(payload),
          });
          let reason = "";
          if (!res.ok) {
            const j = await res.json().catch(() => ({}));
            reason = j.reason ?? `HTTP_${res.status}`;
            if (shouldDeactivateApnsToken(res.status, reason)) {
              await supabase.from("push_tokens").update({ is_active: false }).eq("id", tk.id);
            }
          } else {
            anyAccepted = true;
          }
          await supabase.from("delivery_attempts").insert({ outbox_id: item.id, http_status: res.status, apns_reason: reason || null });
        } catch (err) {
          await supabase.from("delivery_attempts").insert({ outbox_id: item.id, http_status: 0, apns_reason: redactSensitiveError(String(err)) });
        }
      }
      await supabase.from("notification_deliveries").update({ status: anyAccepted ? "accepted" : "failed" }).eq("logical_event_id", item.dedup_key).eq("recipient_id", item.recipient_id);
      await supabase.from("notification_outbox").update({ status: anyAccepted ? "sent" : (item.attempt_count >= 5 ? "failed" : "pending") }).eq("id", item.id);
      if (anyAccepted) accepted++; else failed++;
    }
  }

  return Response.json({ leased: (leased ?? []).length, accepted, skipped, failed });
});
