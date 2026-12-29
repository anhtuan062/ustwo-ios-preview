import { formatDistance, maxThumbnailBytes, safeThumbnail, uuidPattern } from "./contract.ts";

type Parameters = Record<string, string | boolean | null>;
type Result = Record<string, unknown>;
type Services = {
  rpc: (name: string, params: Parameters) => Promise<Result>;
  approve: (auth: string, device: string, params: Parameters) => Promise<Result>;
  download: (path: string) => Promise<Response>;
};

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, x-ustwo-device-session, if-none-match",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Cache-Control": "private, no-store",
  "X-Content-Type-Options": "nosniff",
};

function json(data: Result, status = 200, extra: Record<string, string> = {}) {
  return Response.json(data, { status, headers: { ...headers, ...extra } });
}

function problem(error: string, status: number, retry?: number) {
  return json({ error }, status, retry ? { "Retry-After": String(retry) } : {});
}

async function hash(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return hex(new Uint8Array(digest));
}

function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function code(): string {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // 32 equally likely characters
  return Array.from(crypto.getRandomValues(new Uint8Array(6)), (byte) => alphabet[byte % alphabet.length]).join("");
}

function purpose(value: unknown): value is string {
  return typeof value === "string" && ["widgetkit", "scriptable", "notify"].includes(value);
}

async function readBody(request: Request): Promise<Result> {
  if (!request.body) return {};
  try {
    const bytes = await boundedBytes(request.body, 4096);
    if (!bytes) return {};
    const data = JSON.parse(new TextDecoder().decode(bytes));
    return data && typeof data === "object" && !Array.isArray(data) ? data : {};
  } catch {
    return {};
  }
}

async function boundedBytes(stream: ReadableStream<Uint8Array>, max: number): Promise<Uint8Array | null> {
  const reader = stream.getReader();
  const buffer = new Uint8Array(max);
  let offset = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) return buffer.subarray(0, offset);
      if (offset + value.length > max) { await reader.cancel(); return null; }
      buffer.set(value, offset);
      offset += value.length;
    }
  } finally {
    reader.releaseLock();
  }
}

export function widgetHandler(services: Services) {
  return async (request: Request): Promise<Response> => {
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
    const path = new URL(request.url).pathname.replace(/^.*\/widget-api(?=\/|$)/, "").replace(/^\/widget(?=\/)/, "");
    const authorization = request.headers.get("Authorization") ?? "";
    try {
      if (request.method === "POST" && path === "/pair/start") {
        const body = await readBody(request);
        if (!purpose(body.purpose)) return problem("INVALID_PURPOSE", 400);
        const label = typeof body.device_label === "string" ? Array.from(body.device_label.trim()).slice(0, 60).join("") : "";
        const ip = (request.headers.get("x-forwarded-for")?.split(",").at(-1) ?? "unknown").trim().slice(0, 64);
        const bucket = await hash(`widget-start:${ip}`);
        const secret = hex(crypto.getRandomValues(new Uint8Array(32)));
        const secretHash = await hash(secret);
        for (let attempt = 0; attempt < 3; attempt++) {
          const result = await services.rpc("start_widget_pairing", {
            p_bucket: bucket, p_purpose: body.purpose, p_code: code(), p_secret_hash: secretHash, p_device_label: label || "iPhone",
          });
          if (result.error === "RATE_LIMITED") return problem("RATE_LIMITED", 429, 300);
          if (result.error === "CODE_COLLISION") continue;
          if (typeof result.pairing_id === "string") return json({ ...result, client_secret: secret });
          break;
        }
        return problem("PAIR_START_FAILED", 503);
      }
      if (request.method === "POST" && path === "/pair/approve") {
        const device = request.headers.get("x-ustwo-device-session") ?? "";
        if (!/^Bearer \S+$/.test(authorization) || !uuidPattern.test(device)) return problem("UNAUTHORIZED", 401);
        const body = await readBody(request);
        if (!purpose(body.purpose) || typeof body.short_code !== "string" || !/^[A-Z0-9]{6}$/i.test(body.short_code)) {
          return problem("INVALID_PAIRING", 400);
        }
        const result = await services.approve(authorization, device, {
          p_short_code: body.short_code, p_expected_purpose: body.purpose, p_widget_extras: body.allow_extras === true,
        });
        if (result.error === "RATE_LIMITED") return problem("RATE_LIMITED", 429, 300);
        if (result.error === "UNAUTHORIZED") return problem("UNAUTHORIZED", 401);
        return json(result, result.error ? 400 : 200);
      }
      if (request.method === "POST" && (path === "/pair/claim" || path === "/pair/cancel")) {
        const body = await readBody(request);
        if (typeof body.pairing_id !== "string" || !uuidPattern.test(body.pairing_id) ||
            typeof body.client_secret !== "string" || !/^[0-9a-f]{64}$/.test(body.client_secret)) {
          return problem("INVALID_CLAIM_CREDENTIALS", 400);
        }
        const token = `ustw_${hex(crypto.getRandomValues(new Uint8Array(32)))}`;
        const result = await services.rpc("claim_widget_pairing", {
          p_id: body.pairing_id, p_secret_hash: await hash(body.client_secret), p_token_hash: await hash(token), p_cancel: path === "/pair/cancel",
        });
        if (result.error) {
          const status = result.error === "PAIRING_EXPIRED" ? 410 : result.error === "PAIRING_NOT_FOUND" ? 404 : 403;
          return json(result, status);
        }
        if (result.status === "pending_approval") return json(result, 202);
        if (result.status === "cancelled") return json(result);
        return json({ ...result, access_token: token });
      }

      const thumbnail = request.method === "GET" ? /^\/thumb\/([^/]+)$/.exec(path) : null;
      const latest = request.method === "GET" && path === "/latest";
      const revoke = request.method === "POST" && path === "/revoke";
      if (!latest && !thumbnail && !revoke) return problem("NOT_FOUND", 404);
      if (thumbnail && !uuidPattern.test(thumbnail[1])) return problem("NOT_FOUND", 404);
      const token = /^Bearer (ustw_[a-z0-9_]{50,100})$/.exec(authorization)?.[1];
      if (!token) return problem("UNAUTHORIZED_OR_REVOKED", 401);
      const tokenHash = await hash(token);
      if (revoke) {
        const result = await services.rpc("revoke_widget_token", { p_token_hash: tokenHash });
        return result.revoked ? json({ revoked: true }) : problem("UNAUTHORIZED_OR_REVOKED", 401);
      }

      const result = await services.rpc("read_widget_content", { p_token_hash: tokenHash, p_moment: thumbnail?.[1] ?? null });
      if (result.error === "UNAUTHORIZED_OR_REVOKED") return problem("UNAUTHORIZED_OR_REVOKED", 401);
      if (result.error === "MOMENT_FORBIDDEN") return problem("MOMENT_FORBIDDEN", 403);
      if (result.error === "RATE_LIMITED") return problem("RATE_LIMITED", 429, 60);
      if (result.error) return problem("WIDGET_UNAVAILABLE", 503);
      if (thumbnail) {
        const storage = result.storage_thumbnail_path;
        if (typeof storage !== "string" || !/^[a-z0-9_-]+(?:\/[a-z0-9_.-]+)*\.jpe?g$/i.test(storage) || storage.split("/").some((part) => part === "." || part === "..")) {
          return problem("THUMBNAIL_NOT_FOUND", 404);
        }
        const image = await services.download(storage);
        if (image.status === 404 || image.status === 400) {
          // Storage can return 400 for an absent private object. Distinguish it from other storage failures.
          const error = image.status === 400 ? await image.json().catch(() => null) : null;
          if (image.status === 404 || String(error?.statusCode) === "404" || error?.error === "not_found") {
            return problem("THUMBNAIL_NOT_FOUND", 404);
          }
        }
        if (!image.ok || !image.body) return problem("THUMBNAIL_UNAVAILABLE", 503);
        if (Number(image.headers.get("Content-Length")) > maxThumbnailBytes) {
          await image.body.cancel();
          return problem("THUMBNAIL_NOT_FOUND", 404);
        }
        const bytes = await boundedBytes(image.body, maxThumbnailBytes);
        const jpeg = bytes && safeThumbnail(bytes);
        if (!jpeg) return problem("THUMBNAIL_NOT_FOUND", 404);
        // Recheck after storage I/O so a recall/revocation during download cannot serve bytes.
        const confirmed = await services.rpc("read_widget_content", { p_token_hash: tokenHash, p_moment: thumbnail[1] });
        if (confirmed.error === "UNAUTHORIZED_OR_REVOKED") return problem("UNAUTHORIZED_OR_REVOKED", 401);
        if (confirmed.error === "RATE_LIMITED") return problem("RATE_LIMITED", 429, 60);
        if (confirmed.storage_thumbnail_path !== storage) return problem("MOMENT_FORBIDDEN", 403);
        return new Response(new Uint8Array(jpeg), { headers: { ...headers, "Content-Type": "image/jpeg" } });
      }
      if (!Object.hasOwn(result, "moment_id")) return problem("WIDGET_UNAVAILABLE", 503);
      const { distance_meters, ...payload } = result;
      if (typeof distance_meters === "number") payload.approximate_distance_text = formatDistance(distance_meters);
      // No conditional caching: even an older client's If-None-Match gets a fresh authorized payload.
      return json({ version: "widget-v2", ...payload });
    } catch {
      return problem("WIDGET_UNAVAILABLE", 503);
    }
  };
}
