// Edge Function: deliver-due-items
// Invoked by scheduler (cron) to deliver due scheduled letters & messages and reap orphan media.
// Safe to run repeatedly: DB RPC uses FOR UPDATE SKIP LOCKED + unique constraints (AC12/AC13).

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return new Response("Method Not Allowed", { status: 405 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!serviceKey || req.headers.get("Authorization") !== "Bearer " + serviceKey) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }
  const supabase = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  const { data: deliverySummary, error: delErr } = await supabase.rpc("deliver_due_items", { p_limit: 50 });
  if (delErr) {
    return Response.json({ error: "DELIVERY_UNAVAILABLE" }, { status: 503 });
  }

  // Reap reserved media older than 30 minutes and delete objects from private bucket
  const { data: orphans, error: orphanError } = await supabase.rpc("reap_orphan_media", { p_older_than_minutes: 30 });
  const pathsToDelete: string[] = [];
  for (const row of orphans ?? []) {
    if (row.storage_path) pathsToDelete.push(row.storage_path);
    if (row.thumbnail_path) pathsToDelete.push(row.thumbnail_path);
  }
  const removed = pathsToDelete.length ? await supabase.storage.from("ustwo-media").remove(pathsToDelete) : null;
  const push = await fetch(supabaseUrl + "/functions/v1/dispatch-notifications", {
    method: "POST", headers: { Authorization: "Bearer " + serviceKey }, redirect: "error",
    signal: AbortSignal.timeout(10000),
  }).catch(() => null);

  return Response.json({
    deliveries: deliverySummary,
    orphans_reaped: (orphans ?? []).length,
    dispatch_checked: push?.ok === true,
  }, { status: orphanError || removed?.error || !push?.ok ? 503 : 200 });
});
