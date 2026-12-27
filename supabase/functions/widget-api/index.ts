// Edge Function: widget-api (Section 5.5.1 / HY01-HY06)
// Shared HTTPS API for BOTH WidgetKit (SideStore Full without App Groups) and Scriptable backup.
// Routes:
//   POST /pair/start   -> creates local-secret pairing + 6-char one-time code (5 min TTL)
//   POST /pair/approve -> native authenticated user approves code (via RPC)
//   POST /pair/claim   -> companion proves local secret and receives scoped read-only grant token
//   GET  /latest       -> returns partner's latest allowed moment ONLY (200, 204, 304 after auth, 401/403, 429)
//   GET  /thumb/:id    -> streams authenticated EXIF-stripped thumbnail (never raw storage URL or original)
//   POST /revoke       -> revokes companion grant

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { redactSensitiveError } from "../_shared/validation.ts";

async function sha256Hex(input: string): Promise<string> {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(input));
  return Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function randomCode(len = 6): string {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const bytes = crypto.getRandomValues(new Uint8Array(len));
  return Array.from(bytes, (b) => chars[b % chars.length]).join("");
}

function randomSecret(bytesLen = 32): string {
  const bytes = crypto.getRandomValues(new Uint8Array(bytesLen));
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

function stripStyledCaptionPrefix(raw: string | null | undefined): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  if (trimmed.startsWith("[style:")) {
    const endIdx = trimmed.indexOf("]");
    if (endIdx !== -1) {
      const inner = trimmed.slice(endIdx + 1).trim();
      return inner.length > 0 ? inner : null;
    }
  }
  return trimmed;
}

function formatPartnerStatusText(row: { preset?: string | null; custom_text?: string | null; expires_at?: string | null } | null): string | null {
  if (!row) return null;
  if (row.expires_at && new Date(row.expires_at).getTime() <= Date.now()) return null;
  const custom = (row.custom_text ?? "").trim();
  const presetLabels: Record<string, string> = {
    studying: "Đang học",
    busy: "Đang bận",
    heading_home: "Đang về",
    free: "Đang rảnh",
    sleeping: "Đang ngủ",
    commuting: "Đang đi đường",
    eating: "Đang ăn",
    missing_you: "Đang nhớ bạn",
    resting: "Đang nghỉ ngơi",
  };
  const presetText = row.preset && row.preset !== "custom" ? (presetLabels[row.preset] ?? null) : null;
  if (presetText && custom) return `${presetText} · ${custom}`;
  if (presetText) return presetText;
  return custom || null;
}

function haversineMeters(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const R = 6371000;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(a)));
}

function formatApproxDistanceVi(meters: number): string {
  if (meters < 100) return "Đang ở cạnh bạn";
  if (meters < 1000) return `Cách ~${Math.round(meters / 10) * 10} m`;
  const km = (meters / 1000).toFixed(1).replace(".", ",");
  return `Cách ~${km} km`;
}

function computeLoveDaysCount(startDateIso: string | null | undefined, tz: string | null | undefined): number | null {
  if (!startDateIso) return null;
  const start = new Date(startDateIso);
  if (Number.isNaN(start.getTime())) return null;
  const zone = tz || "Asia/Ho_Chi_Minh";
  const fmt = new Intl.DateTimeFormat("en-CA", { timeZone: zone, year: "numeric", month: "2-digit", day: "2-digit" });
  const startYmd = fmt.format(start);
  const nowYmd = fmt.format(new Date());
  const startUtc = Date.parse(`${startYmd}T00:00:00Z`);
  const nowUtc = Date.parse(`${nowYmd}T00:00:00Z`);
  if (Number.isNaN(startUtc) || Number.isNaN(nowUtc) || nowUtc < startUtc) return null;
  return Math.floor((nowUtc - startUtc) / 86400000) + 1;
}

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, x-ustwo-device-session, if-none-match",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }

  const url = new URL(req.url);
  const path = url.pathname.replace(/^.*\/widget-api/, "") || "/";
  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  // 1. POST /pair/start — called by WidgetKit, Scriptable, or UsTwo Notify before pairing
  if (req.method === "POST" && (path === "/pair/start" || path === "/widget/pair/start")) {
    const body = await req.json().catch(() => ({}));
    const purpose = body?.purpose;
    const deviceLabel = String(body?.device_label ?? "iPhone").slice(0, 60);
    if (!["widgetkit", "scriptable", "notify"].includes(purpose)) {
      return Response.json({ error: "INVALID_PURPOSE" }, { status: 400, headers: CORS_HEADERS });
    }
    const clientSecret = randomSecret(32);
    const secretHash = await sha256Hex(clientSecret);
    const shortCode = randomCode(6);

    const { data, error } = await admin.from("companion_pairings").insert({
      purpose,
      short_code: shortCode,
      secret_hash: secretHash,
      device_label: deviceLabel,
    }).select("id, short_code, expires_at").single();

    if (error || !data) {
      return Response.json({ error: redactSensitiveError(error?.message ?? "PAIR_START_FAILED") }, { status: 500, headers: CORS_HEADERS });
    }

    return Response.json({
      pairing_id: data.id,
      short_code: data.short_code,
      client_secret: clientSecret, // Stored ONLY locally in extension/Scriptable/PWA — NEVER put in deep link!
      expires_at: data.expires_at,
    }, { status: 200, headers: CORS_HEADERS });
  }

  // 2. POST /pair/approve — called by authenticated native UsTwo app
  if (req.method === "POST" && (path === "/pair/approve" || path === "/widget/pair/approve")) {
    const authHeader = req.headers.get("Authorization") ?? "";
    const deviceHeader = req.headers.get("x-ustwo-device-session") ?? "";
    const body = await req.json().catch(() => ({}));
    if (!authHeader.startsWith("Bearer ") || !deviceHeader) {
      return Response.json({ error: "UNAUTHORIZED" }, { status: 401, headers: CORS_HEADERS });
    }
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader, "x-ustwo-device-session": deviceHeader } },
      auth: { persistSession: false },
    });
    const { data, error } = await userClient.rpc("approve_companion_pairing", {
      p_short_code: String(body?.short_code ?? ""),
      p_expected_purpose: body?.purpose ?? null,
    });
    if (error) {
      return Response.json({ error: redactSensitiveError(error.message) }, { status: 400, headers: CORS_HEADERS });
    }
    return Response.json(data, { status: 200, headers: CORS_HEADERS });
  }

  // 3. POST /pair/claim — companion presents pairing_id + client_secret to obtain scoped grant token
  if (req.method === "POST" && (path === "/pair/claim" || path === "/widget/pair/claim")) {
    const body = await req.json().catch(() => ({}));
    const pairingId = String(body?.pairing_id ?? "");
    const clientSecret = String(body?.client_secret ?? "");
    if (!pairingId || !clientSecret) {
      return Response.json({ error: "MISSING_CLAIM_CREDENTIALS" }, { status: 400, headers: CORS_HEADERS });
    }

    const { data: pairing } = await admin.from("companion_pairings").select("*").eq("id", pairingId).maybeSingle();
    if (!pairing) {
      return Response.json({ error: "PAIRING_NOT_FOUND" }, { status: 404, headers: CORS_HEADERS });
    }
    if (new Date(pairing.expires_at).getTime() < Date.now()) {
      await admin.from("companion_pairings").update({ status: "expired" }).eq("id", pairingId);
      return Response.json({ error: "PAIRING_EXPIRED" }, { status: 410, headers: CORS_HEADERS });
    }
    if (pairing.status === "pending") {
      return Response.json({ status: "pending_approval" }, { status: 202, headers: CORS_HEADERS });
    }
    if (pairing.status !== "approved") {
      return Response.json({ error: "PAIRING_NOT_CLAIMABLE" }, { status: 403, headers: CORS_HEADERS });
    }

    const providedHash = await sha256Hex(clientSecret);
    if (providedHash !== pairing.secret_hash) {
      await admin.from("companion_pairings").update({ attempt_count: pairing.attempt_count + 1 }).eq("id", pairingId);
      return Response.json({ error: "INVALID_SECRET" }, { status: 403, headers: CORS_HEADERS });
    }

    // Verify couple & primary device session are still active
    const { data: couple } = await admin.from("couples").select("status, pair_version").eq("id", pairing.couple_id).single();
    if (!couple || couple.status !== "active") {
      return Response.json({ error: "COUPLE_NOT_ACTIVE" }, { status: 403, headers: CORS_HEADERS });
    }

    const rawGrantToken = `ustw_${pairing.purpose}_${randomSecret(28)}`;
    const tokenHash = await sha256Hex(rawGrantToken);

    const { data: grant, error: grantErr } = await admin.from("widget_grants").insert({
      user_id: pairing.user_id,
      couple_id: pairing.couple_id,
      pair_version: couple.pair_version,
      device_session_id: pairing.device_session_id,
      companion_type: pairing.purpose,
      device_label: pairing.device_label,
      token_hash: tokenHash,
    }).select("id, companion_type, expires_at").single();

    if (grantErr || !grant) {
      return Response.json({ error: "GRANT_CREATION_FAILED" }, { status: 500, headers: CORS_HEADERS });
    }

    await admin.from("companion_pairings").update({ status: "claimed", claimed_at: new Date().toISOString() }).eq("id", pairingId);

    return Response.json({
      grant_id: grant.id,
      companion_type: grant.companion_type,
      access_token: rawGrantToken,
      expires_at: grant.expires_at,
    }, { status: 200, headers: CORS_HEADERS });
  }

  // Helper: authenticate scoped companion token (ONLY allows widgetkit/scriptable for photo endpoints; blocks notify token! HY04)
  async function authenticateWidgetGrant(allowedTypes: string[]) {
    const auth = req.headers.get("Authorization") ?? "";
    if (!auth.startsWith("Bearer ")) return null;
    const raw = auth.slice(7).trim();
    if (!raw) return null;
    const tokenHash = await sha256Hex(raw);

    const { data: grant } = await admin
      .from("widget_grants")
      .select("*, couples!inner(*), device_sessions!inner(is_active, revoked_at)")
      .eq("token_hash", tokenHash)
      .eq("is_active", true)
      .is("revoked_at", null)
      .maybeSingle();

    if (!grant) return null;
    if (!allowedTypes.includes(grant.companion_type)) return null;
    if (new Date(grant.expires_at).getTime() <= Date.now()) return null;
    if (grant.couples.status !== "active" || grant.couples.pair_version !== grant.pair_version) return null;
    if (!grant.device_sessions.is_active || grant.device_sessions.revoked_at) return null;

    await admin.from("widget_grants").update({ last_used_at: new Date().toISOString() }).eq("id", grant.id);
    return grant;
  }

  // 4. GET /latest — Partner's latest allowed moment ONLY (re-checks auth BEFORE ETag 304! HY05/HY06)
  if (req.method === "GET" && (path === "/latest" || path === "/widget/latest")) {
    const grant = await authenticateWidgetGrant(["widgetkit", "scriptable"]);
    if (!grant) {
      return Response.json({ error: "UNAUTHORIZED_OR_REVOKED" }, { status: 401, headers: CORS_HEADERS });
    }

    // Check receiver's own allow_widget_photos preference
    const { data: settings } = await admin
      .from("sharing_settings")
      .select("allow_widget_photos")
      .eq("user_id", grant.user_id)
      .maybeSingle();

    if (settings && settings.allow_widget_photos === false) {
      return new Response(null, { status: 204, headers: { ...CORS_HEADERS, "Cache-Control": "no-store" } });
    }

    // Fetch latest non-recalled moment FROM PARTNER ONLY where sender allowed widget & media is ready & not one-time
    const { data: moments } = await admin
      .from("moments")
      .select("id, caption, created_at, sender_id, media!inner(id, media_kind, status, is_one_time, thumbnail_path, unlock_at)")
      .eq("couple_id", grant.couple_id)
      .eq("pair_version", grant.pair_version)
      .neq("sender_id", grant.user_id)
      .eq("allow_widget", true)
      .is("recalled_at", null)
      .eq("media.status", "ready")
      .eq("media.is_one_time", false)
      .order("created_at", { ascending: false })
      .limit(1);

    const latest = moments?.[0];
    const partnerId: string | null =
      grant.couples.user_a_id === grant.user_id ? grant.couples.user_b_id : grant.couples.user_a_id;

    // Fetch partner's profile name, active status, battery sharing settings, safe location summary, and recent screen touch (last 2 hours)
    const twoHoursAgoIso = new Date(Date.now() - 2 * 3600 * 1000).toISOString();
    const [
      { data: partnerProfile },
      { data: partnerStatusRow },
      { data: partnerSharing },
      { data: partnerGrant },
      { data: coupleLocations },
      { data: latestTouchRow },
    ] = await Promise.all([
      partnerId
        ? admin.from("profiles").select("display_name").eq("id", partnerId).maybeSingle()
        : Promise.resolve({ data: null }),
      admin
        .from("statuses")
        .select("preset, custom_text, expires_at, battery_level, is_charging, updated_at")
        .eq("couple_id", grant.couple_id)
        .neq("user_id", grant.user_id)
        .order("updated_at", { ascending: false })
        .limit(1)
        .maybeSingle(),
      partnerId
        ? admin.from("sharing_settings").select("share_battery, share_charging").eq("user_id", partnerId).maybeSingle()
        : Promise.resolve({ data: null }),
      partnerId
        ? admin.from("location_grants").select("mode, revoked_at, live_expires_at").eq("user_id", partnerId).maybeSingle()
        : Promise.resolve({ data: null }),
      admin
        .from("latest_locations")
        .select("user_id, latitude, longitude, accuracy_meters, speed_mps, place_label, measured_at, expires_at")
        .eq("couple_id", grant.couple_id)
        .eq("pair_version", grant.pair_version),
      admin
        .from("touch_events")
        .select("id, kind, note, created_at")
        .eq("couple_id", grant.couple_id)
        .eq("pair_version", grant.pair_version)
        .neq("sender_id", grant.user_id)
        .gte("created_at", twoHoursAgoIso)
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle(),
    ]);

    const partnerStatusText = formatPartnerStatusText(partnerStatusRow);
    const partnerBatteryPercent =
      partnerSharing?.share_battery && typeof partnerStatusRow?.battery_level === "number"
        ? partnerStatusRow.battery_level
        : null;
    const partnerIsCharging =
      partnerSharing?.share_charging && typeof partnerStatusRow?.is_charging === "boolean"
        ? partnerStatusRow.is_charging
        : null;

    const nowMs = Date.now();
    const maxFreshMs = 30 * 60 * 1000;
    const partnerLoc = (coupleLocations ?? []).find((l: { user_id: string }) => l.user_id !== grant.user_id) ?? null;
    const ownLoc = (coupleLocations ?? []).find((l: { user_id: string }) => l.user_id === grant.user_id) ?? null;

    const isGrantActive =
      partnerGrant &&
      partnerGrant.mode !== "private" &&
      !partnerGrant.revoked_at &&
      (partnerGrant.mode !== "live" || !partnerGrant.live_expires_at || new Date(partnerGrant.live_expires_at).getTime() > nowMs);
    const isPartnerLocValid =
      isGrantActive &&
      partnerLoc &&
      (!partnerLoc.expires_at || new Date(partnerLoc.expires_at).getTime() > nowMs);

    let partnerLocationLabel: string | null = null;
    let approximateDistanceText: string | null = null;
    let partnerLocationUpdatedAt: string | null = null;

    if (isPartnerLocValid && partnerLoc) {
      partnerLocationUpdatedAt = partnerLoc.measured_at ?? null;
      const trimmedPlace = String(partnerLoc.place_label ?? "").trim();
      if (trimmedPlace) {
        partnerLocationLabel = trimmedPlace;
      } else if (typeof partnerLoc.speed_mps === "number" && partnerLoc.speed_mps >= 2.5) {
        partnerLocationLabel = "Đang di chuyển";
      } else {
        partnerLocationLabel = "Đang chia sẻ vị trí";
      }

      const partnerFresh = partnerLoc.measured_at && nowMs - new Date(partnerLoc.measured_at).getTime() <= maxFreshMs;
      const ownFresh = ownLoc?.measured_at && nowMs - new Date(ownLoc.measured_at).getTime() <= maxFreshMs;
      if (
        partnerFresh &&
        ownFresh &&
        typeof partnerLoc.latitude === "number" &&
        typeof partnerLoc.longitude === "number" &&
        typeof ownLoc.latitude === "number" &&
        typeof ownLoc.longitude === "number"
      ) {
        const dist = haversineMeters(ownLoc.latitude, ownLoc.longitude, partnerLoc.latitude, partnerLoc.longitude);
        approximateDistanceText = formatApproxDistanceVi(dist);
      }
    }

    const partnerName = partnerProfile?.display_name ?? "Người ấy";
    const loveDaysCount = computeLoveDaysCount(grant.couples.start_date, grant.couples.timezone);
    const dayCounterLabel = String(grant.couples.day_counter_label ?? "").trim() || "ngày quen nhau";
    const latestTouchKind: string | null = latestTouchRow?.kind ?? null;
    const latestTouchNote: string | null =
      grant.allow_caption && latestTouchRow?.note
        ? String(latestTouchRow.note).trim().slice(0, 80) || null
        : null;
    const latestTouchAt: string | null = latestTouchRow?.created_at ?? null;
    const statusStamp = `${partnerStatusRow?.updated_at ?? "none"}-${partnerLocationUpdatedAt ?? "noloc"}-${approximateDistanceText ?? "nodist"}-${latestTouchRow?.id ?? "notouch"}`;

    if (!latest) {
      if (!partnerStatusText && loveDaysCount === null && !partnerLocationLabel && !latestTouchKind) {
        return new Response(null, { status: 204, headers: { ...CORS_HEADERS, "Cache-Control": "no-store" } });
      }
      const noPhotoEtag = `"v${grant.pair_version}-nophoto-${statusStamp}-${loveDaysCount ?? 0}-${dayCounterLabel}"`;
      const expiresAt = new Date(Date.now() + 6 * 3600 * 1000).toISOString();
      return Response.json({
        moment_id: null,
        media_kind: null,
        version: noPhotoEtag,
        sender_name: null,
        partner_name: partnerName,
        caption: null,
        partner_status_text: partnerStatusText,
        partner_battery_percent: partnerBatteryPercent,
        partner_is_charging: partnerIsCharging,
        partner_location_label: partnerLocationLabel,
        approximate_distance_text: approximateDistanceText,
        partner_location_updated_at: partnerLocationUpdatedAt,
        latest_touch_kind: latestTouchKind,
        latest_touch_note: latestTouchNote,
        latest_touch_at: latestTouchAt,
        love_days_count: loveDaysCount,
        day_counter_label: dayCounterLabel,
        created_at: null,
        expires_at: expiresAt,
        thumbnail_path: null,
        deep_link: latestTouchKind ? `ustwo://touch/${latestTouchKind}` : "ustwo://home",
        couple_name: grant.couples.relationship_name,
      }, {
        status: 200,
        headers: { ...CORS_HEADERS, ETag: noPhotoEtag, "Cache-Control": "private, max-age=60" },
      });
    }

    const etag = `"v${grant.pair_version}-${latest.id}-${statusStamp}-${loveDaysCount ?? 0}-${dayCounterLabel}"`;
    if (req.headers.get("If-None-Match") === etag) {
      return new Response(null, { status: 304, headers: { ...CORS_HEADERS, ETag: etag } });
    }

    const { data: senderProfile } = await admin.from("profiles").select("display_name").eq("id", latest.sender_id).maybeSingle();
    const expiresAt = new Date(Date.now() + 6 * 3600 * 1000).toISOString();
    const mediaMeta = Array.isArray(latest.media) ? latest.media[0] : latest.media;
    const mediaKind = mediaMeta?.media_kind ?? "photo";

    return Response.json({
      moment_id: latest.id,
      media_kind: mediaKind,
      version: etag,
      sender_name: senderProfile?.display_name ?? partnerName,
      partner_name: partnerName,
      caption: grant.allow_caption ? stripStyledCaptionPrefix(latest.caption) : null,
      partner_status_text: partnerStatusText,
      partner_battery_percent: partnerBatteryPercent,
      partner_is_charging: partnerIsCharging,
      partner_location_label: partnerLocationLabel,
      approximate_distance_text: approximateDistanceText,
      partner_location_updated_at: partnerLocationUpdatedAt,
      latest_touch_kind: latestTouchKind,
      latest_touch_note: latestTouchNote,
      latest_touch_at: latestTouchAt,
      love_days_count: loveDaysCount,
      day_counter_label: dayCounterLabel,
      created_at: latest.created_at,
      expires_at: expiresAt,
      thumbnail_path: `/thumb/${latest.id}`,
      deep_link: `ustwo://moment/${latest.id}`,
      couple_name: grant.couples.relationship_name,
    }, {
      status: 200,
      headers: { ...CORS_HEADERS, ETag: etag, "Cache-Control": "private, max-age=60" },
    });
  }

  // 5. GET /thumb/:momentId — streams authenticated EXIF-stripped thumbnail (blocks recalled/chat-only/one-time, HY05)
  if (req.method === "GET" && (path.startsWith("/thumb/") || path.startsWith("/widget/thumb/"))) {
    const grant = await authenticateWidgetGrant(["widgetkit", "scriptable"]);
    if (!grant) {
      return Response.json({ error: "UNAUTHORIZED_OR_REVOKED" }, { status: 401, headers: CORS_HEADERS });
    }
    const momentId = path.split("/").pop() ?? "";
    const { data: moment } = await admin
      .from("moments")
      .select("id, media!inner(media_kind, thumbnail_path, storage_path, status, is_one_time)")
      .eq("id", momentId)
      .eq("couple_id", grant.couple_id)
      .eq("pair_version", grant.pair_version)
      .neq("sender_id", grant.user_id)
      .eq("allow_widget", true)
      .is("recalled_at", null)
      .eq("media.status", "ready")
      .eq("media.is_one_time", false)
      .maybeSingle();

    const mediaRow = Array.isArray(moment?.media) ? moment?.media[0] : moment?.media;
    if (!mediaRow) {
      return Response.json({ error: "THUMBNAIL_NOT_AVAILABLE" }, { status: 403, headers: CORS_HEADERS });
    }
    // Never stream raw MP4 bytes as JPEG thumbnail for videos (UIImage cannot decode MP4)
    const storagePath = mediaRow.media_kind === "video"
      ? mediaRow.thumbnail_path
      : (mediaRow.thumbnail_path || mediaRow.storage_path);
    if (!storagePath) {
      return Response.json({ error: "THUMBNAIL_NOT_FOUND" }, { status: 404, headers: CORS_HEADERS });
    }
    const { data: blob, error: dlErr } = await admin.storage.from("ustwo-media").download(storagePath);
    if (dlErr || !blob) {
      return Response.json({ error: "THUMBNAIL_NOT_FOUND" }, { status: 404, headers: CORS_HEADERS });
    }
    return new Response(blob, {
      status: 200,
      headers: {
        ...CORS_HEADERS,
        "Content-Type": "image/jpeg",
        "Cache-Control": "private, max-age=300",
      },
    });
  }

  // 6. POST /revoke — self-revoke from companion
  if (req.method === "POST" && (path === "/revoke" || path === "/widget/revoke")) {
    const grant = await authenticateWidgetGrant(["widgetkit", "scriptable", "notify"]);
    if (!grant) {
      return Response.json({ error: "UNAUTHORIZED" }, { status: 401, headers: CORS_HEADERS });
    }
    await admin.from("widget_grants").update({ is_active: false, revoked_at: new Date().toISOString() }).eq("id", grant.id);
    await admin.from("web_push_subscriptions").update({ is_active: false, revoked_at: new Date().toISOString() }).eq("grant_id", grant.id);
    return Response.json({ revoked: true }, { status: 200, headers: CORS_HEADERS });
  }

  return Response.json({ error: "NOT_FOUND" }, { status: 404, headers: CORS_HEADERS });
});
