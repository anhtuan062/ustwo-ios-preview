import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import nodemailer from "npm:nodemailer@6.10.1";

const base = Deno.env.get("SUPABASE_URL") ?? "";
const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const auth = { persistSession: false, autoRefreshToken: false };
const admin = createClient(base, service, { auth });
const uuid = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;

function reply(data: Record<string, unknown>, status = 200) {
  return Response.json(data, { status, headers: { "Cache-Control": "no-store" } });
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply({ error: "METHOD_NOT_ALLOWED" }, 405);
  const bearer = /^Bearer (\S+)$/.exec(request.headers.get("Authorization") ?? "")?.[1];
  const device = request.headers.get("x-ustwo-device-session") ?? "";
  if (!bearer || !uuid.test(device)) return reply({ error: "UNAUTHORIZED" }, 401);
  const owner = createClient(base, anon, { auth, global: { headers: {
    Authorization: "Bearer " + bearer, "x-ustwo-device-session": device,
  } } });
  let preparedId: string | undefined;
  try {
    const { data: user, error: authError } = await owner.auth.getUser(bearer);
    if (authError || !user.user) return reply({ error: "UNAUTHORIZED" }, 401);
    const body = await request.json().catch(() => null);
    const email = typeof body?.email === "string" && body.email.length <= 254 ? body.email : null;
    const existing = typeof body?.invitation_id === "string" && uuid.test(body.invitation_id) ? body.invitation_id : null;
    if (!email && !existing) return reply({ error: "INVALID_INVITATION_EMAIL" }, 400);
    const smtp = Deno.env.get("INVITE_SMTP_HOST");
    const sender = Deno.env.get("INVITE_SMTP_FROM");
    const port = Number(Deno.env.get("INVITE_SMTP_PORT") || "465");
    if (!smtp || !sender || ![465, 587].includes(port)) return reply({ error: "EMAIL_DELIVERY_UNAVAILABLE" }, 503);
    const { data: invitation, error } = await owner.rpc("prepare_couple_invitation", { p_email: email, p_existing: existing });
    if (error || !invitation) {
      const message = ["RATE_LIMITED", "INVALID_INVITATION_EMAIL", "ACTIVE_DEVICE_SESSION_REQUIRED"].find((code) => code === error?.message) || "INVITE_UNAVAILABLE";
      return reply({ error: message }, message === "RATE_LIMITED" ? 429 : 400);
    }
    preparedId = invitation.id;
    const { data: identity, error: lookupError } = await admin.rpc("invitation_auth_identity", { p_id: preparedId });
    if (lookupError || !identity) throw Error("AUTH_LOOKUP");
    const link = new URL("ustwo://auth-callback");
    link.searchParams.set("invitation", invitation.id);
    if (identity.has_password) {
      link.searchParams.set("flow", "join");
    } else {
      const kind = identity.exists ? "magiclink" : "invite";
      const result = await admin.auth.admin.generateLink({ type: kind, email: invitation.email });
      if (result.error || !result.data.properties.hashed_token) throw Error("AUTH_LINK");
      link.searchParams.set("flow", "invite");
      link.searchParams.set("otp_type", kind);
      link.searchParams.set("token_hash", result.data.properties.hashed_token);
    }
    const username = Deno.env.get("INVITE_SMTP_USER");
    const password = Deno.env.get("INVITE_SMTP_PASSWORD");
    const mail = nodemailer.createTransport({
      host: smtp, port, secure: port === 465, requireTLS: true,
      auth: username && password ? { user: username, pass: password } : undefined,
      connectionTimeout: 5000, greetingTimeout: 5000, socketTimeout: 8000,
    });
    const url = link.href.replaceAll("&", "&amp;");
    const sent = await mail.sendMail({
      from: sender, to: invitation.email, subject: "Lời mời ghép đôi trong UsTwo",
      text: "Bạn có một lời mời riêng tư trong UsTwo. Mở trên iPhone để tiếp tục: " + link.href,
      html: '<html lang="vi"><h1>Lời mời ghép đôi trong UsTwo</h1><p>Mở lời mời trên iPhone bằng đúng tài khoản nhận thư. Cả hai sẽ xác nhận riêng trong ứng dụng.</p><p><a href="' +
        url + '">Mở lời mời</a></p><p>Lời mời hết hạn sau khoảng một giờ. Nếu bạn không chờ thư này, hãy bỏ qua.</p></html>',
    });
    const accepted = Array.isArray(sent.accepted) && sent.accepted.length > 0;
    const completion = await admin.rpc("complete_invitation_email", { p_id: preparedId, p_sent: accepted });
    if (!accepted || completion.error || completion.data !== true) return reply({ error: "EMAIL_DELIVERY_UNAVAILABLE" }, 503);
    return reply({ status: "sent" });
  } catch {
    if (preparedId) await admin.rpc("complete_invitation_email", { p_id: preparedId, p_sent: false });
    return reply({ error: "EMAIL_DELIVERY_UNAVAILABLE" }, 503);
  }
});
