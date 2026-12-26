#!/usr/bin/env node
/**
 * Update the email & password of the 2 existing UsTwo couple accounts IN-PLACE
 * (preserves couple_id, photos, chat, calendar, and all existing data).
 *
 * Usage (PowerShell):
 *   $env:SUPABASE_URL = "https://xxxxx.supabase.co"
 *   $env:SUPABASE_SERVICE_ROLE_KEY = "eyJhbGci..."
 *   $env:USTWO_NEW_A_EMAIL = "1@ustwo.app"
 *   $env:USTWO_NEW_A_PASSWORD = "111111"
 *   $env:USTWO_NEW_B_EMAIL = "2@ustwo.app"
 *   $env:USTWO_NEW_B_PASSWORD = "222222"
 *   node scripts/update-couple-login.mjs
 */

const baseUrl = (process.env.SUPABASE_URL || "").replace(/\/$/, "");
const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY || "";
const newAEmail = (process.env.USTWO_NEW_A_EMAIL || "1@ustwo.app").trim();
const newAPass = (process.env.USTWO_NEW_A_PASSWORD || "111111").trim();
const newBEmail = (process.env.USTWO_NEW_B_EMAIL || "2@ustwo.app").trim();
const newBPass = (process.env.USTWO_NEW_B_PASSWORD || "222222").trim();

if (!baseUrl || !serviceKey || serviceKey.includes("<") || serviceKey.includes("YOUR_")) {
  console.error("Thiếu SUPABASE_URL hoặc SUPABASE_SERVICE_ROLE_KEY (dùng khóa Legacy service_role eyJhbGci...).");
  process.exit(1);
}
if (newAPass.length < 6 || newBPass.length < 6) {
  console.error("Supabase Auth bắt buộc mật khẩu tối thiểu 6 ký tự (ví dụ: 111111 và 222222).");
  process.exit(1);
}

async function adminFetch(path, options = {}) {
  const res = await fetch(`${baseUrl}${path}`, {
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
  try { json = text ? JSON.parse(text) : null; } catch { json = { raw: text }; }
  if (!res.ok) throw new Error(`HTTP ${res.status} on ${path}: ${JSON.stringify(json)}`);
  return json;
}

async function main() {
  // Fetch seat 1 & seat 2 from couple_members so we update in-place without losing any data
  const members = await adminFetch(`/rest/v1/couple_members?select=user_id,seat&order=seat.asc`);
  if (!Array.isArray(members) || members.length < 2) {
    throw new Error("Không tìm thấy đủ 2 thành viên trong couple_members.");
  }
  const seat1 = members.find((m) => m.seat === 1) || members[0];
  const seat2 = members.find((m) => m.seat === 2) || members[1];

  await adminFetch(`/auth/v1/admin/users/${seat1.user_id}`, {
    method: "PUT",
    body: JSON.stringify({ email: newAEmail, password: newAPass, email_confirm: true }),
  });

  await adminFetch(`/auth/v1/admin/users/${seat2.user_id}`, {
    method: "PUT",
    body: JSON.stringify({ email: newBEmail, password: newBPass, email_confirm: true }),
  });

  console.log("Đã cập nhật thành công thông tin đăng nhập cho 2 tài khoản (giữ nguyên toàn bộ dữ liệu cặp đôi):");
  console.log(`- Tài khoản 1 (Seat 1): ${newAEmail} (trên app mới chỉ cần gõ "${newAEmail.replace(/@ustwo\.app$/i, "")}")`);
  console.log(`- Tài khoản 2 (Seat 2): ${newBEmail} (trên app mới chỉ cần gõ "${newBEmail.replace(/@ustwo\.app$/i, "")}")`);
}

main().catch((err) => {
  console.error("Cập nhật thất bại:", err.message);
  process.exit(1);
});
