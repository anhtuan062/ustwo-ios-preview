import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { widgetHandler } from "./handler.ts";

const base = Deno.env.get("SUPABASE_URL") ?? "";
const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const auth = { persistSession: false, autoRefreshToken: false };
const admin = createClient(base, serviceKey, { auth });

Deno.serve(widgetHandler({
  async rpc(name, params) {
    const { data, error } = await admin.rpc(name, params);
    if (error) throw new Error("WIDGET_RPC_FAILED");
    return typeof data === "boolean" ? { revoked: data } : data;
  },
  async approve(authorization, device, params) {
    const user = createClient(base, anonKey, {
      global: { headers: { Authorization: authorization, "x-ustwo-device-session": device } }, auth,
    });
    const { data: identity, error: authError } = await user.auth.getUser(authorization.slice(7));
    if (authError || !identity.user) return { error: "UNAUTHORIZED" };
    const { data, error } = await user.rpc("approve_companion_pairing", params);
    if (error) throw new Error("WIDGET_APPROVAL_FAILED");
    return data;
  },
  download(path) {
    const resource = path.split("/").map(encodeURIComponent).join("/");
    return fetch(`${base}/storage/v1/object/authenticated/ustwo-media/${resource}`, {
      headers: { Authorization: `Bearer ${serviceKey}`, apikey: serviceKey }, redirect: "error", signal: AbortSignal.timeout(6000),
    });
  },
}));
