// Shared Web Push (VAPID) validation, SSRF protection, single-channel routing, and error classification (HY08-HY12).

const ALLOWED_PUSH_HOST_SUFFIXES = [
  ".push.apple.com",
  "fcm.googleapis.com",
  "updates.push.services.mozilla.com",
  ".notify.windows.com",
];

/**
 * Validates that a PushSubscription endpoint is HTTPS and points to a legitimate Web Push provider
 * (prevents SSRF / arbitrary internal URL probing).
 */
export function isValidPushEndpoint(rawUrl: string): boolean {
  let parsed: URL;
  try {
    parsed = new URL(rawUrl);
  } catch {
    return false;
  }
  if (parsed.protocol !== "https:" || parsed.username || parsed.password || parsed.port || parsed.hash || rawUrl.length > 2048) return false;
  const host = parsed.hostname.toLowerCase();
  if (host === "localhost" || host === "127.0.0.1" || host.startsWith("10.") || host.startsWith("192.168.")) {
    return false;
  }
  return ALLOWED_PUSH_HOST_SUFFIXES.some((suffix) =>
    suffix.startsWith(".") ? host.endsWith(suffix) : host === suffix
  );
}

/**
 * Redacts PushSubscription endpoint URLs and p256dh/auth secrets before logging (HY11).
 */
export function redactPushSecrets(text: string): string {
  return text
    .replace(/https:\/\/[^\s"']+/gi, "[PUSH_ENDPOINT_REDACTED]")
    .replace(/(p256dh|auth|auth_key|vapid_private_key)["':=\s]+[A-Za-z0-9+/_=-]{8,}/gi, "$1=[REDACTED]")
    .slice(0, 240);
}

/**
 * Discreet Web Push payload: NEVER contains chat body, GPS coordinates, media URL, or tokens (Section 5.5.4).
 */
export function buildDiscreetWebPushPayload(input: {
  eventType: string;
  opaqueRefId: string;
  logicalEventId: string;
  deepLink: string;
}): {
  title: string;
  body: string;
  tag: string;
  ref: string;
  deepLink: string;
  eventType: string;
} {
  const bodies: Record<string, string> = {
    message: "Bạn có tin nhắn mới",
    moment: "Có ảnh khoảnh khắc mới",
    touch: "Người ấy vừa gửi một tương tác nhỏ",
    miss_match: "Hai bạn vừa cùng nhớ nhau!",
    letter_due: "Có một lá thư đã đến giờ mở",
    duo_invite: "Người ấy mời bạn chụp Ảnh đôi",
    place_event: "Có cập nhật địa điểm quen thuộc",
    anniversary: "Hôm nay có cột mốc đặc biệt của hai bạn",
  };
  return {
    title: "UsTwo",
    body: bodies[input.eventType] ?? "Bạn có cập nhật mới",
    tag: `ustwo-${input.logicalEventId}`,
    ref: input.opaqueRefId,
    deepLink: input.deepLink,
    eventType: input.eventType,
  };
}

/**
 * Single-channel selector (HY10): guarantees APNs and Web Push are NEVER sent in parallel for the same logical event.
 */
export function selectDeliveryChannel(params: {
  preferredChannel: "web_push" | "apns" | "none";
  hasActiveApnsToken: boolean;
  hasActiveWebPushSub: boolean;
}): "web_push" | "apns" | "none" {
  if (params.preferredChannel === "none") return "none";
  if (params.preferredChannel === "apns" && params.hasActiveApnsToken) return "apns";
  if (params.hasActiveWebPushSub) return "web_push";
  if (params.hasActiveApnsToken) return "apns";
  return "none";
}

/**
 * Classifies push service HTTP responses (HY11):
 * - 404/410 -> deactivate subscription permanently
 * - 429 -> retry after Retry-After header (capped)
 * - 5xx -> bounded exponential backoff
 * - 401/403 -> configuration error (do not loop infinitely)
 */
export function classifyWebPushResponse(
  httpStatus: number,
  retryAfterHeader?: string | null,
  attemptCount = 1
): { action: "accepted" | "deactivate" | "retry" | "config_error"; retryAfterSeconds?: number } {
  if (httpStatus >= 200 && httpStatus < 300) {
    return { action: "accepted" };
  }
  if (httpStatus === 404 || httpStatus === 410) {
    return { action: "deactivate" };
  }
  if (httpStatus === 401 || httpStatus === 403) {
    return { action: "config_error" };
  }
  if (httpStatus === 429) {
    const seconds = Number(retryAfterHeader);
    const dateDelay = retryAfterHeader ? (Date.parse(retryAfterHeader) - Date.now()) / 1000 : 0;
    const delay = Number.isFinite(seconds) && seconds > 0 ? seconds : Number.isFinite(dateDelay) && dateDelay > 0 ? Math.ceil(dateDelay) : 60;
    return { action: "retry", retryAfterSeconds: delay };
  }
  if (httpStatus === 0 || httpStatus >= 500) {
    const delay = Math.min(300, 15 * Math.pow(2, Math.max(0, Math.min(attemptCount, 4) - 1)));
    return { action: "retry", retryAfterSeconds: delay };
  }
  return { action: "config_error" };
}
