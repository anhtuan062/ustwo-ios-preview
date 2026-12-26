// Edge Function: media-access
// Authenticated media gateway: verifies active couple, active device session, unlock_at (AC12),
// recall state (AC08), and atomic one-time consumption before streaming or issuing short-lived URL.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { redactSensitiveError } from "../_shared/validation.ts";

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return new Response("Method Not Allowed", { status: 405 });
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const deviceHeader = req.headers.get("x-ustwo-device-session") ?? "";
  if (!authHeader.startsWith("Bearer ") || !deviceHeader) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  const body = await req.json().catch(() => null);
  const mediaId = body?.media_id;
  const variant = body?.variant === "thumbnail" ? "thumbnail" : "original";
  if (!mediaId || typeof mediaId !== "string") {
    return Response.json({ error: "MEDIA_ID_REQUIRED" }, { status: 400 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const ttlSeconds = Number(Deno.env.get("USTWO_MEDIA_SIGNED_URL_TTL_SECONDS") ?? "60");

  // Call RPC under the CALLER's JWT + device session header so RLS & active session are strictly enforced
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader, "x-ustwo-device-session": deviceHeader } },
    auth: { persistSession: false },
  });

  const { data: grant, error: grantErr } = await userClient.rpc("consume_one_time_media", {
    p_media_id: mediaId,
  });

  if (grantErr || !grant?.granted) {
    return Response.json(
      { error: grant?.reason ?? redactSensitiveError(grantErr?.message ?? "FORBIDDEN") },
      { status: 403 }
    );
  }

  const adminClient = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });
  const targetPath = variant === "thumbnail"
    ? String(grant.storage_path).replace(/\/original$/, "/thumb.jpg")
    : String(grant.storage_path);

  // For one-time media: stream directly (no reusable signed URL left valid!)
  if (grant.one_time && !grant.owner) {
    const { data: blob, error: dlErr } = await adminClient.storage.from("ustwo-media").download(targetPath);
    if (dlErr || !blob) {
      return Response.json({ error: "MEDIA_OBJECT_NOT_FOUND" }, { status: 404 });
    }
    return new Response(blob, {
      status: 200,
      headers: {
        "Content-Type": blob.type || "application/octet-stream",
        "Cache-Control": "no-store, max-age=0",
      },
    });
  }

  // Standard media: short-lived signed URL (default 60s)
  const { data: signed, error: signErr } = await adminClient.storage
    .from("ustwo-media")
    .createSignedUrl(targetPath, Math.min(Math.max(ttlSeconds, 30), 120));

  if (signErr || !signed?.signedUrl) {
    return Response.json({ error: "SIGN_URL_FAILED" }, { status: 500 });
  }

  return Response.json({
    signed_url: signed.signedUrl,
    expires_in_seconds: Math.min(Math.max(ttlSeconds, 30), 120),
    one_time: false,
  });
});
