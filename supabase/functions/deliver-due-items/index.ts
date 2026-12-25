// Edge Function: deliver-due-items
// Invoked by scheduler (cron) to deliver due scheduled letters & messages and reap orphan media.
// Safe to run repeatedly: DB RPC uses FOR UPDATE SKIP LOCKED + unique constraints (AC12/AC13).

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { redactSensitiveError } from "../_shared/validation.ts";

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return new Response("Method Not Allowed", { status: 405 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const supabase = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  const { data: deliverySummary, error: delErr } = await supabase.rpc("deliver_due_items", { p_limit: 50 });
  if (delErr) {
    return Response.json({ error: redactSensitiveError(delErr.message) }, { status: 500 });
  }

  // Reap reserved media older than 30 minutes and delete objects from private bucket
  const { data: orphans } = await supabase.rpc("reap_orphan_media", { p_older_than_minutes: 30 });
  const pathsToDelete: string[] = [];
  for (const row of orphans ?? []) {
    if (row.storage_path) pathsToDelete.push(row.storage_path);
    if (row.thumbnail_path) pathsToDelete.push(row.thumbnail_path);
  }
  if (pathsToDelete.length > 0) {
    await supabase.storage.from("ustwo-media").remove(pathsToDelete);
  }

  return Response.json({
    deliveries: deliverySummary,
    orphans_reaped: (orphans ?? []).length,
  });
});
