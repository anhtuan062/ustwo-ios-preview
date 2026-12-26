#!/usr/bin/env node
/**
 * Validate Web Push / VAPID environment configuration without printing private keys.
 */

export function checkWebPushConfig(env) {
  const errors = [];
  if (!env.VAPID_SUBJECT || (!env.VAPID_SUBJECT.startsWith("mailto:") && !env.VAPID_SUBJECT.startsWith("https://"))) {
    errors.push("VAPID_SUBJECT phải bắt đầu bằng mailto: hoặc https://");
  }
  if (!env.VAPID_PUBLIC_KEY || env.VAPID_PUBLIC_KEY.length < 80 || env.VAPID_PUBLIC_KEY.includes("YOUR_")) {
    errors.push("VAPID_PUBLIC_KEY không hợp lệ hoặc còn giá trị mẫu");
  }
  if (!env.VAPID_PRIVATE_KEY || env.VAPID_PRIVATE_KEY.length < 40 || env.VAPID_PRIVATE_KEY.includes("YOUR_")) {
    errors.push("VAPID_PRIVATE_KEY không hợp lệ hoặc còn giá trị mẫu");
  }
  if (!env.NOTIFY_ORIGIN || !env.NOTIFY_ORIGIN.startsWith("https://")) {
    errors.push("NOTIFY_ORIGIN phải là tên miền HTTPS ổn định (ví dụ https://ustwo-notify.pages.dev)");
  }
  return { ok: errors.length === 0, errors };
}

if (process.argv[1]?.endsWith("check-config.mjs")) {
  const res = checkWebPushConfig(process.env);
  if (!res.ok) {
    console.error("KIỂM TRA CẤU HÌNH WEB PUSH THẤT BẠI:");
    for (const e of res.errors) console.error(`  - ${e}`);
    process.exit(1);
  }
  console.log("WEB PUSH CONFIG PASS: VAPID & NOTIFY_ORIGIN hợp lệ.");
}
