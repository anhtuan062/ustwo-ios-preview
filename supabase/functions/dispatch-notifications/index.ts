import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { importPKCS8, SignJWT } from "npm:jose@5.10.0";
import { buildDiscreetApnsPayload, shouldDeactivateApnsToken } from "../_shared/apns.ts";
import { isWithinQuietHours } from "../_shared/validation.ts";
import { classifyWebPushResponse, isValidPushEndpoint, selectDeliveryChannel } from "../_shared/webpush.ts";

const env = (key: string) => Deno.env.get(key) ?? "";
const base = env("SUPABASE_URL"), service = env("SUPABASE_SERVICE_ROLE_KEY");
const auth = { persistSession: false, autoRefreshToken: false };
const db = createClient(base, service, { auth });
const uuid = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const types: Record<string, string> = {
  message: "notify_messages", moment: "notify_moments", letter_due: "notify_letters", place_event: "notify_places",
  anniversary: "notify_milestones", duo_invite: "notify_fun", game_turn: "notify_fun",
};
const publicKey = env("VAPID_PUBLIC_KEY"), privateKey = env("VAPID_PRIVATE_KEY"), subject = env("VAPID_SUBJECT");
const isWebConfigured = Boolean(publicKey && privateKey && subject);
const team = env("APNS_TEAM_ID"), keyId = env("APNS_KEY_ID"), keyData = env("APNS_PRIVATE_KEY_P8_BASE64"), topic = env("APNS_BUNDLE_ID");
let apnsCredential: { jwt: string; until: number } | undefined;

function data<T>(result: { data: T; error: unknown }): T {
  if (result.error) throw Error("DB_OPERATION_FAILED");
  return result.data;
}

function tagOf(outboxId: string) { return "ustwo-" + outboxId; }

function entryRef(route: string): string | null {
  const id = route.split(/[/?=]/).at(-1) ?? "";
  return uuid.test(id) ? id : null;
}

function localTime(timezone: string): string {
  try {
    return new Intl.DateTimeFormat("en-GB", { timeZone: timezone, hourCycle: "h23", hour: "2-digit", minute: "2-digit" }).format(new Date());
  } catch { return localTime("Asia/Ho_Chi_Minh"); }
}

type EventItem = {
  id: string; couple_id: string; pair_version: number; recipient_id: string; event_type: string; dedup_key: string;
  deep_link: string; discreet_title: string; discreet_body: string; target_grant_id: string | null;
  expires_at: string; leased_until: string; attempt_count: number;
};

async function eventContent(item: EventItem, showSender: boolean) {
  const type = item.event_type;
  const id = entryRef(item.deep_link);
  const output: { kind: string; deepLink: string; tag: string; sender?: string; voice?: boolean } = {
    kind: type, deepLink: "ustwo://home", tag: tagOf(item.id),
  };
  let sender: string | undefined;
  if (type === "message" || type === "moment") {
    if (!id) return null;
    const table = type === "message" ? "messages" : "moments";
    const fields = type === "message" ? "sender_id,kind,delivered_at,expires_at,scheduled_for,media_id" : "sender_id,media_id";
    const row = data(await db.from(table).select(fields).eq("id", id).eq("couple_id", item.couple_id)
      .eq("pair_version", item.pair_version).is("recalled_at", null).maybeSingle()) as Record<string, string | null> | null;
    if (!row || row.sender_id === item.recipient_id || (row.expires_at && Date.parse(row.expires_at) <= Date.now()) ||
      (row.scheduled_for && (Date.parse(row.scheduled_for) > Date.now() || !row.delivered_at))) return null;
    if (row.media_id) {
      const media = data(await db.from("media").select("status,unlock_at").eq("id", row.media_id).eq("couple_id", item.couple_id)
        .eq("pair_version", item.pair_version).maybeSingle());
      if (media?.status !== "ready" || (media.unlock_at && Date.parse(media.unlock_at) > Date.now())) return null;
    }
    output.deepLink = type === "message" ? "ustwo://chat?messageId=" + id : "ustwo://moment/" + id + "?source=notification";
    sender = row.sender_id ?? undefined;
    if (type === "message" && row.kind === "voice") output.voice = true;
  } else if (type === "letter_due") {
    if (!id) return null;
    const row = data(await db.from("letters").select("id,status,unlock_at").eq("id", id)
      .eq("couple_id", item.couple_id).eq("pair_version", item.pair_version).eq("recipient_id", item.recipient_id).maybeSingle());
    if (!row || row.status !== "delivered" || (row.unlock_at && Date.parse(row.unlock_at) > Date.now())) return null;
    output.deepLink = "ustwo://letter/" + id;
  } else if (type === "place_event") {
    output.deepLink = "ustwo://map";
  } else if (type === "duo_invite" || type === "game_turn") {
    if (id) {
      const table = type === "duo_invite" ? "duo_sessions" : "game_sessions";
      const scoped = db.from(table).select("status").eq("id", id).eq("couple_id", item.couple_id);
      const target = data(await (type === "duo_invite" ? scoped.eq("pair_version", item.pair_version) : scoped).maybeSingle());
      if (!target || ["cancelled", "declined", "expired", "finished", "completed", "abandoned"].includes(target.status)) return null;
    }
    output.deepLink = "ustwo://fun";
  } else if (type === "anniversary" && id && item.deep_link.startsWith("ustwo://calendar/")) {
    const row = data(await db.from("calendar_events").select("id").eq("id", id).eq("couple_id", item.couple_id).maybeSingle());
    if (!row) return null;
    output.deepLink = "ustwo://calendar/" + id;
  }
  if (showSender && sender) {
    const profile = await db.from("profiles").select("display_name").eq("id", sender).maybeSingle();
    if (!profile.error && profile.data?.display_name) output.sender = profile.data.display_name;
  }
  return output;
}

function setOutbox(item: EventItem, status: string, reason: string | null = null, seconds = 0) {
  return db.from("notification_outbox").update({ status, last_error: reason, leased_until: null,
    next_attempt_at: new Date(Date.now() + seconds * 1000).toISOString(), updated_at: new Date().toISOString(),
  }).eq("id", item.id).eq("status", "leased").eq("leased_until", item.leased_until).select("id").maybeSingle();
}

async function appleJWT(): Promise<string> {
  if (apnsCredential && apnsCredential.until > Date.now()) return apnsCredential.jwt;
  const key = await importPKCS8(atob(keyData), "ES256");
  const jwt = await new SignJWT({}).setProtectedHeader({ alg: "ES256", kid: keyId })
    .setIssuer(team).setIssuedAt().sign(key);
  apnsCredential = { jwt, until: Date.now() + 30 * 60 * 1000 };
  return jwt;
}

async function dispatch(item: EventItem) {
  const state = async (status: string, reason: string | null = null, delay = 0) => {
    data(await setOutbox(item, status, reason, delay));
    return status;
  };
  const couple = data(await db.from("couples").select("status,pair_version,timezone").eq("id", item.couple_id).maybeSingle());
  const members = data(await db.from("couple_members").select("user_id").eq("couple_id", item.couple_id).not("confirmed_at", "is", null).is("rejected_at", null));
  if (!couple || couple.status !== "active" || item.pair_version !== couple.pair_version || members?.length !== 2 ||
      !members.some((member) => member.user_id === item.recipient_id)) return await state("cancelled", "PAIR_INACTIVE");
  const prefs = data(await db.rpc("notify_account_preferences", { p_user: item.recipient_id, p_couple: item.couple_id, p_patch: null }));
  const isTest = item.event_type === "test";
  if (!isTest && (!types[item.event_type] || prefs[types[item.event_type]] === false || prefs.muted_types.includes(item.event_type))) {
    return await state("cancelled", "MUTED");
  }
  if (!isTest && prefs.quiet_enabled && isWithinQuietHours(localTime(prefs.timezone), prefs.quiet_start, prefs.quiet_end)) {
    return await state("cancelled", "QUIET_HOURS");
  }
  const payload = await eventContent(item, prefs.notify_preview === true);
  if (!payload) return await state("cancelled", "RESOURCE_UNAVAILABLE");

  let web = db.from("web_push_subscriptions").select(
    "id,endpoint,p256dh,auth_key,grant_id,device_session_id,widget_grants!inner(companion_type,is_active,revoked_at,expires_at,pair_version),device_sessions!inner(is_active,revoked_at,user_id)",
  ).eq("user_id", item.recipient_id).eq("couple_id", item.couple_id).eq("pair_version", item.pair_version)
    .eq("is_active", true).is("revoked_at", null).eq("widget_grants.companion_type", "notify").eq("widget_grants.is_active", true)
    .is("widget_grants.revoked_at", null).eq("widget_grants.pair_version", item.pair_version)
    .gt("widget_grants.expires_at", new Date().toISOString()).eq("device_sessions.is_active", true).is("device_sessions.revoked_at", null)
    .eq("device_sessions.user_id", item.recipient_id);
  if (isTest) {
    if (!item.target_grant_id) return await state("cancelled", "MISSING_TEST_TARGET");
    web = web.eq("grant_id", item.target_grant_id);
  }
  const webTargets = data(await web) ?? [];
  const apple = isTest || !team || !keyId || !topic || !keyData ? [] : data(await db.from("push_tokens")
    .select("id,token,environment,device_sessions!inner(is_active,revoked_at,user_id)").eq("user_id", item.recipient_id)
    .eq("is_active", true).eq("device_sessions.is_active", true).is("device_sessions.revoked_at", null)
    .eq("device_sessions.user_id", item.recipient_id)) ?? [];
  const proposed = isTest ? "web_push" : selectDeliveryChannel({
    preferredChannel: prefs.preferred_channel,
    hasActiveApnsToken: apple.length > 0,
    hasActiveWebPushSub: webTargets.length > 0 && isWebConfigured && prefs.web_push_enabled,
  });
  if (proposed === "none") return await state("cancelled", webTargets.length && !isWebConfigured ? "VAPID_NOT_CONFIGURED" : "NO_ACTIVE_CHANNEL");
  if (isTest && !isWebConfigured) return await state("failed", "VAPID_NOT_CONFIGURED");
  const stored = await db.from("notification_deliveries").upsert({
    outbox_id: item.id, logical_event_id: item.dedup_key, recipient_id: item.recipient_id, channel: proposed,
  }, { onConflict: "logical_event_id,recipient_id", ignoreDuplicates: true });
  if (stored.error) throw Error("LEDGER_FAILED");
  const ledger = data(await db.from("notification_deliveries").select("id,channel,status").eq("logical_event_id", item.dedup_key)
    .eq("recipient_id", item.recipient_id).single());
  if (!ledger) throw Error("LEDGER_MISSING");
  if (!isTest && ledger.channel === "web_push" && !prefs.web_push_enabled) return await state("cancelled", "WEB_PUSH_DISABLED");
  const prior = data(await db.from("notify_delivery_targets").select("target_id,state").eq("delivery_id", ledger.id)) ?? [];
  const results = new Map(prior.map((row) => [row.target_id, row.state]));
  let retrySeconds = 0;
  const remainingTTL = Math.max(1, Math.floor((Date.parse(item.expires_at) - Date.now()) / 1000));
  const webpush = ledger.channel === "web_push" && isWebConfigured ? (await import("npm:web-push@3.6.7")).default : null;
  webpush?.setVapidDetails(subject, publicKey, privateKey);
  const targets = ledger.channel === "web_push" ? webTargets : apple;
  for (const target of targets) {
    if (results.has(target.id) && results.get(target.id) !== "retry") continue;
    let status = 0;
    let retryAfter: string | null = null;
    let appleReason: string | undefined;
    if ("endpoint" in target) {
      if (!webpush || !isValidPushEndpoint(target.endpoint)) continue;
      try {
        status = (await webpush.sendNotification({ endpoint: target.endpoint, keys: { p256dh: target.p256dh, auth: target.auth_key } },
          JSON.stringify(payload), { TTL: Math.min(remainingTTL, 3600), timeout: 5000 })).statusCode ?? 201;
      } catch (error) {
        const response = error as { statusCode?: number; headers?: Record<string, string> };
        status = response.statusCode ?? 0;
        retryAfter = response.headers?.["retry-after"] ?? null;
      }
    } else {
      if (!/^[a-f0-9]{32,200}$/i.test(target.token)) continue;
      try {
        const host = target.environment === "development" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
        const notification = buildDiscreetApnsPayload({ ...item, deep_link: payload.deepLink }, { muted: false });
        const response = await fetch("https://" + host + "/3/device/" + target.token, {
          method: "POST", redirect: "error", signal: AbortSignal.timeout(5000),
          headers: { "apns-topic": topic, "apns-push-type": "alert", authorization: "bearer " + await appleJWT(),
            "apns-collapse-id": tagOf(item.id) },
          body: JSON.stringify(notification),
        });
        status = response.status;
        retryAfter = response.headers.get("Retry-After");
        if (!response.ok) appleReason = (await response.json().catch(() => ({}))).reason;
      } catch { /* network retry */ }
    }
    const classification = classifyWebPushResponse(status, retryAfter, item.attempt_count);
    const gone = "endpoint" in target ? classification.action === "deactivate" : shouldDeactivateApnsToken(status, appleReason);
    const targetState = classification.action === "accepted" ? "accepted" : gone ? "gone"
      : classification.action === "retry" ? "retry" : "failed";
    data(await db.from("notify_delivery_targets").upsert({
      delivery_id: ledger.id, target_id: target.id, state: targetState, updated_at: new Date().toISOString(),
    }, { onConflict: "delivery_id,target_id" }));
    results.set(target.id, targetState);
    if (gone) {
      if ("endpoint" in target) {
        data(await db.from("web_push_subscriptions").update({ is_active: false, revoked_at: new Date().toISOString() })
          .eq("id", target.id).eq("grant_id", target.grant_id));
      } else {
        data(await db.from("push_tokens").update({ is_active: false }).eq("id", target.id));
      }
    }
    if (targetState === "retry") retrySeconds = Math.max(retrySeconds, classification.retryAfterSeconds ?? 30);
  }
  if (retrySeconds && item.attempt_count < 5 && retrySeconds < remainingTTL) {
    return await state("pending", "RETRY_SCHEDULED", retrySeconds + Math.floor(Math.random() * 5));
  }
  const accepted = ledger.status === "accepted" || [...results.values()].includes("accepted");
  data(await db.from("notification_deliveries").update({ status: accepted ? "accepted" : "failed", updated_at: new Date().toISOString() }).eq("id", ledger.id));
  return await state(accepted ? "sent" : "failed", accepted ? null : "DELIVERY_FAILED");
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return Response.json({ error: "METHOD_NOT_ALLOWED" }, { status: 405 });
  const bearer = /^Bearer (\S+)$/.exec(request.headers.get("Authorization") ?? "")?.[1];
  if (!bearer) return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  try {
    let couple: string | null = null;
    let requested: string | null = null;
    if (bearer !== service) {
      const device = request.headers.get("x-ustwo-device-session") ?? "";
      if (!uuid.test(device)) return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
      const user = createClient(base, env("SUPABASE_ANON_KEY"), { auth, global: { headers: {
        Authorization: "Bearer " + bearer, "x-ustwo-device-session": device,
      } } });
      const identity = await user.auth.getUser(bearer);
      if (identity.error || !identity.data.user) return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
      couple = data(await user.rpc("active_couple_id"));
      if (!couple) return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
    } else {
      const body = await request.json().catch(() => ({}));
      requested = uuid.test(body.outbox_id ?? "") ? body.outbox_id : null;
    }
    const items: EventItem[] = data(await db.rpc("lease_notify_queue", { p_couple: couple, p_id: requested })) ?? [];
    let status = "pending";
    for (const item of items) {
      try { status = await dispatch(item); }
      catch {
        status = "pending";
        await setOutbox(item, item.attempt_count < 5 ? "pending" : "failed", "DISPATCH_UNAVAILABLE", 60);
      }
    }
    return requested ? Response.json({ status }) : Response.json({ processed: items.length });
  } catch {
    return Response.json({ error: "DISPATCH_UNAVAILABLE" }, { status: 503 });
  }
});
