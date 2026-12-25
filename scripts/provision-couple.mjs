#!/usr/bin/env node
/**
 * Admin provisioning script for UsTwo.
 * Creates EXACTLY two accounts (Seat 1 & Seat 2) and one pending couple row.
 * Public signup stays disabled in supabase/config.toml.
 *
 * Usage:
 *   SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... \
 *   USTWO_USER_A_EMAIL=... USTWO_USER_A_PASSWORD=... \
 *   USTWO_USER_B_EMAIL=... USTWO_USER_B_PASSWORD=... \
 *   node scripts/provision-couple.mjs
 */

const requiredEnv = [
  "SUPABASE_URL",
  "SUPABASE_SERVICE_ROLE_KEY",
  "USTWO_USER_A_EMAIL",
  "USTWO_USER_A_PASSWORD",
  "USTWO_USER_B_EMAIL",
  "USTWO_USER_B_PASSWORD",
];

function validateEnv(env) {
  const missing = requiredEnv.filter((k) => !env[k] || env[k].includes("CHANGE_ME") || env[k].includes("YOUR_"));
  if (missing.length > 0) {
    throw new Error(`Thiếu hoặc chưa thay giá trị mẫu cho biến môi trường: ${missing.join(", ")}`);
  }
  if (env.USTWO_USER_A_EMAIL.toLowerCase() === env.USTWO_USER_B_EMAIL.toLowerCase()) {
    throw new Error("Email người A và người B phải khác nhau.");
  }
  if (env.USTWO_USER_A_PASSWORD.length < 10 || env.USTWO_USER_B_PASSWORD.length < 10) {
    throw new Error("Mật khẩu mỗi tài khoản phải tối thiểu 10 ký tự.");
  }
}

async function adminFetch(baseUrl, serviceKey, path, options = {}) {
  const res = await fetch(`${baseUrl.replace(/\/$/, "")}${path}`, {
    ...options,
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
      "Content-Type": "application/json",
      ...(options.headers || {}),
    },
  });
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = { raw: text };
  }
  if (!res.ok) {
    throw new Error(`HTTP ${res.status} on ${path}: ${JSON.stringify(json)}`);
  }
  return json;
}

async function ensureUser(baseUrl, serviceKey, email, password, displayName) {
  const list = await adminFetch(baseUrl, serviceKey, `/auth/v1/admin/users?page=1&per_page=50`);
  const existing = (list.users || []).find((u) => (u.email || "").toLowerCase() === email.toLowerCase());
  if (existing) {
    return existing;
  }
  return adminFetch(baseUrl, serviceKey, `/auth/v1/admin/users`, {
    method: "POST",
    body: JSON.stringify({
      email,
      password,
      email_confirm: true,
      user_metadata: { display_name: displayName },
    }),
  });
}

async function main() {
  validateEnv(process.env);
  const baseUrl = process.env.SUPABASE_URL;
  const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const nameA = process.env.USTWO_USER_A_NAME || "Người A";
  const nameB = process.env.USTWO_USER_B_NAME || "Người B";
  const coupleName = process.env.USTWO_COUPLE_NAME || "Hai đứa mình";
  const tz = process.env.USTWO_COUPLE_TIMEZONE || "Asia/Ho_Chi_Minh";

  const userA = await ensureUser(baseUrl, serviceKey, process.env.USTWO_USER_A_EMAIL, process.env.USTWO_USER_A_PASSWORD, nameA);
  const userB = await ensureUser(baseUrl, serviceKey, process.env.USTWO_USER_B_EMAIL, process.env.USTWO_USER_B_PASSWORD, nameB);

  const result = await adminFetch(baseUrl, serviceKey, `/rest/v1/rpc/admin_provision_couple`, {
    method: "POST",
    body: JSON.stringify({
      p_user_a: userA.id,
      p_name_a: nameA,
      p_user_b: userB.id,
      p_name_b: nameB,
      p_couple_name: coupleName,
      p_timezone: tz,
    }),
  });

  console.log("Provision thành công cặp UsTwo (trạng thái pending chờ hai người xác nhận):");
  console.log(JSON.stringify({ couple_id: result.couple_id, status: result.status, seat_1: userA.id, seat_2: userB.id }, null, 2));
}

if (import.meta.url === `file://${process.argv[1]}` || process.argv[1]?.endsWith("provision-couple.mjs")) {
  main().catch((err) => {
    console.error("Provision thất bại:", err.message);
    process.exit(1);
  });
}

export { validateEnv };
