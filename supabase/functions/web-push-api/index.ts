import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { isValidPushEndpoint } from "../_shared/webpush.ts";

const base = Deno.env.get("SUPABASE_URL") ?? "";
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const origin = Deno.env.get("NOTIFY_ORIGIN");
const admin = createClient(base, service, { auth: { persistSession: false } });

Deno.serve(async (req) => {
  const caller = req.headers.get("Origin");
  const headers = new Headers({
    "Access-Control-Allow-Headers": "authorization, content-type", "Access-Control-Allow-Methods": "GET, POST, PUT, OPTIONS",
    "Cache-Control": "no-store", Vary: "Origin",
  });
  if (origin && caller === origin) headers.set("Access-Control-Allow-Origin", origin);
  const reply = (data: Record<string, unknown>, status = 200) => Response.json(data, { status, headers });
  if (caller && caller !== origin) return reply({ error: "ORIGIN_NOT_ALLOWED" }, 403);
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers });
  const path = new URL(req.url).pathname.replace(/^.*\/web-push-api(?=\/|$)/, "");
  try {
    if (req.method === "GET" && path === "/vapid-public-key") {
      const key = Deno.env.get("VAPID_PUBLIC_KEY");
      return key ? reply({ vapid_public_key: key }) : reply({ error: "VAPID_NOT_CONFIGURED" }, 503);
    }
    const token = /^Bearer (ustw_[a-z0-9_]{50,100})$/.exec(req.headers.get("Authorization") ?? "")?.[1];
    if (!token) return reply({ error: "GRANT_INVALID_OR_REVOKED" }, 401);
    const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token)));
    const hash = Array.from(digest, (byte) => byte.toString(16).padStart(2, "0")).join("");
    const { data: grants, error: scopeError } = await admin.rpc("resolve_notify_grant", { p_hash: hash });
    if (scopeError) throw Error("GRANT_LOOKUP");
    const grant = grants?.[0];
    if (!grant) return reply({ error: "GRANT_INVALID_OR_REVOKED" }, 401);
    const body = req.method === "GET" ? {} : await req.json().catch(() => null);
    if (!body || Array.isArray(body) || typeof body !== "object") return reply({ error: "INVALID_REQUEST" }, 400);

    if ((req.method === "GET" || req.method === "POST") && path === "/status" ||
        req.method === "POST" && ["/subscribe", "/unsubscribe"].includes(path)) {
      const action = path.slice(1);
      const endpoint = typeof body.endpoint === "string" ? body.endpoint : null;
      if (endpoint && !isValidPushEndpoint(endpoint)) return reply({ error: "INVALID_PUSH_SUBSCRIPTION" }, 400);
      const publicKey = body.keys?.p256dh, secret = body.keys?.auth;
      const keyPattern = /^[a-zA-Z0-9_-]+={0,2}$/;
      if (action === "subscribe" && (!endpoint || typeof publicKey !== "string" || typeof secret !== "string" ||
          !keyPattern.test(publicKey) || !keyPattern.test(secret) || ![87, 88].includes(publicKey.length) ||
          ![22, 24].includes(secret.length))) return reply({ error: "INVALID_PUSH_SUBSCRIPTION" }, 400);
      const { data, error } = await admin.rpc("notify_subscription", {
        p_hash: hash, p_action: action, p_endpoint: endpoint, p_key: action === "subscribe" ? publicKey : null,
        p_auth: action === "subscribe" ? secret : null,
      });
      if (error) throw Error("SUBSCRIPTION_WRITE");
      if (data.error) return reply(data, data.error === "GRANT_INVALID_OR_REVOKED" ? 401 : data.error === "ENDPOINT_IN_USE" ? 409 : 404);
      if (action !== "status") return reply(data);
      const { data: preferences, error: preferencesError } = await admin.rpc("notify_account_preferences", {
        p_user: grant.user_id, p_couple: grant.couple_id, p_patch: null,
      });
      if (preferencesError) throw Error("PREF_READ");
      return reply({ ...data, preferences });
    }
    if (req.method === "PUT" && path === "/preferences") {
      const { data, error } = await admin.rpc("notify_account_preferences", {
        p_user: grant.user_id, p_couple: grant.couple_id, p_patch: body,
      });
      if (error?.message === "INVALID_NOTIFY_PREFERENCES") return reply({ error: error.message }, 400);
      if (error) throw Error("PREF_WRITE");
      return reply({ updated: true, preferences: data });
    }
    if (req.method === "POST" && path === "/test-self") {
      const { data, error } = await admin.rpc("queue_notify_test", { p_hash: hash });
      if (error) throw Error("TEST_ENQUEUE");
      if (data.error === "RATE_LIMITED") {
        headers.set("Retry-After", "30");
        return reply(data, 429);
      }
      if (data.error) return reply(data, data.error === "GRANT_INVALID_OR_REVOKED" ? 401 : 409);
      try {
        const response = await fetch(base + "/functions/v1/dispatch-notifications", {
          method: "POST", headers: { Authorization: "Bearer " + service, "Content-Type": "application/json" },
          redirect: "error", signal: AbortSignal.timeout(5500), body: JSON.stringify({ outbox_id: data.outbox_id }),
        });
        const result = await response.json().catch(() => ({}));
        if (response.ok && result.status === "sent") return reply({ queued: true, state: "accepted" });
        if (response.ok && ["failed", "cancelled", "expired"].includes(result.status)) return reply({ error: "TEST_NOT_SENT" }, 503);
      } catch { /* durable queue will retry */ }
      return reply({ queued: true, state: "queued" }, 202);
    }
    return reply({ error: "NOT_FOUND" }, 404);
  } catch {
    return reply({ error: "NOTIFY_UNAVAILABLE" }, 503);
  }
});
