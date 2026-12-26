import test from "node:test";
import assert from "node:assert/strict";
import {
  detectMagicMime,
  validateMediaUpload,
  isWithinQuietHours,
  redactSensitiveError,
} from "../functions/_shared/validation.ts";
import {
  buildDiscreetApnsPayload,
  shouldDeactivateApnsToken,
  computeBackoffSeconds,
} from "../functions/_shared/apns.ts";
import {
  isValidPushEndpoint,
  redactPushSecrets,
  buildDiscreetWebPushPayload,
  selectDeliveryChannel,
  classifyWebPushResponse,
} from "../functions/_shared/webpush.ts";
import { generateVapidKeyPair } from "../../scripts/webpush/generate-vapid.mjs";
import { checkWebPushConfig } from "../../scripts/webpush/check-config.mjs";
import { validateEnv } from "../../scripts/provision-couple.mjs";

test("MIME magic-byte validation accepts real JPEG/PNG/HEIC and rejects spoofed HTML/SVG", () => {
  const jpeg = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0, 16, 0x4a, 0x46, 0x49, 0x46, 0, 1]);
  assert.equal(detectMagicMime(jpeg), "image/jpeg");
  assert.equal(validateMediaUpload({ declaredMime: "image/jpeg", byteSize: 4096, mediaKind: "photo", headerBytes: jpeg }).ok, true);

  const png = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13]);
  assert.equal(detectMagicMime(png), "image/png");

  const heic = new Uint8Array([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63]);
  assert.equal(detectMagicMime(heic), "image/heic");

  const fakeHtml = new TextEncoder().encode("<html><script>alert(1)</script></html>");
  const bad = validateMediaUpload({ declaredMime: "image/jpeg", byteSize: 512, mediaKind: "photo", headerBytes: fakeHtml });
  assert.equal(bad.ok, false);
  assert.equal(bad.error, "UNRECOGNIZED_FILE_SIGNATURE");
});

test("Media limits enforce max size (25 MiB) and max video/voice durations", () => {
  const tooBig = validateMediaUpload({ declaredMime: "image/jpeg", byteSize: 30 * 1024 * 1024, mediaKind: "photo" });
  assert.equal(tooBig.ok, false);
  assert.equal(tooBig.error, "MEDIA_SIZE_OUT_OF_LIMIT");

  const longVideo = validateMediaUpload({ declaredMime: "video/mp4", byteSize: 1024 * 1024, mediaKind: "video", durationSeconds: 90 });
  assert.equal(longVideo.ok, false);
  assert.equal(longVideo.error, "VIDEO_TOO_LONG");

  const validVoice = validateMediaUpload({ declaredMime: "audio/m4a", byteSize: 200_000, mediaKind: "voice", durationSeconds: 45 });
  assert.equal(validVoice.ok, true);
});

test("Quiet hours handles both same-day and overnight windows", () => {
  assert.equal(isWithinQuietHours("23:30", "23:00", "07:00"), true);
  assert.equal(isWithinQuietHours("02:15", "23:00", "07:00"), true);
  assert.equal(isWithinQuietHours("14:00", "23:00", "07:00"), false);
  assert.equal(isWithinQuietHours("13:15", "12:00", "14:00"), true);
  assert.equal(isWithinQuietHours("15:00", "12:00", "14:00"), false);
});

test("Privacy redaction strips emails, GPS coordinates, and Bearer tokens", () => {
  const msg = "Auth Bearer eyJhbGciOiJIUzI1NiJ9.abc.def failed for an@example.com at 10.776912, 106.700981";
  const redacted = redactSensitiveError(msg);
  assert.equal(redacted.includes("eyJhbGci"), false);
  assert.equal(redacted.includes("an@example.com"), false);
  assert.equal(redacted.includes("10.776912"), false);
  assert.ok(redacted.includes("[REDACTED]"));
  assert.ok(redacted.includes("[EMAIL_REDACTED]"));
  assert.ok(redacted.includes("[COORDS_REDACTED]"));
});

test("APNs discreet payload omits sound during quiet hours & classifies invalid tokens", () => {
  const quietPayload = buildDiscreetApnsPayload(
    { id: "1", event_type: "moment", deep_link: "ustwo://moment/123", discreet_title: "UsTwo", discreet_body: "Có khoảnh khắc mới", attempt_count: 1 },
    { muted: true }
  );
  assert.equal(quietPayload.aps.sound, undefined);
  assert.equal(quietPayload.deep_link, "ustwo://moment/123");

  assert.equal(shouldDeactivateApnsToken(410, "Unregistered"), true);
  assert.equal(shouldDeactivateApnsToken(400, "BadDeviceToken"), true);
  assert.equal(shouldDeactivateApnsToken(503, "ServiceUnavailable"), false);
  assert.deepEqual([1, 2, 3, 4, 5].map(computeBackoffSeconds), [10, 20, 40, 80, 160]);
});

test("Provisioning validator rejects placeholder passwords, weak passwords, or identical emails", () => {
  assert.throws(() => validateEnv({
    SUPABASE_URL: "http://127.0.0.1:54321",
    SUPABASE_SERVICE_ROLE_KEY: "test-key",
    USTWO_USER_A_EMAIL: "same@test.local",
    USTWO_USER_A_PASSWORD: "StrongPassword123!",
    USTWO_USER_B_EMAIL: "same@test.local",
    USTWO_USER_B_PASSWORD: "StrongPassword456!",
  }));
  assert.doesNotThrow(() => validateEnv({
    SUPABASE_URL: "http://127.0.0.1:54321",
    SUPABASE_SERVICE_ROLE_KEY: "test-key",
    USTWO_USER_A_EMAIL: "a@test.local",
    USTWO_USER_A_PASSWORD: "StrongPassword123!",
    USTWO_USER_B_EMAIL: "b@test.local",
    USTWO_USER_B_PASSWORD: "StrongPassword456!",
  }));
});

test("Web Push endpoint validation allows Apple/FCM/Mozilla HTTPS and blocks SSRF/HTTP", () => {
  assert.equal(isValidPushEndpoint("https://web.push.apple.com/QH123456"), true);
  assert.equal(isValidPushEndpoint("https://fcm.googleapis.com/fcm/send/abc"), true);
  assert.equal(isValidPushEndpoint("http://web.push.apple.com/insecure"), false);
  assert.equal(isValidPushEndpoint("https://127.0.0.1:8080/internal"), false);
  assert.equal(isValidPushEndpoint("https://evil.example.com/steal"), false);
});

test("HY10: Single-channel delivery selector never dispatches APNs and Web Push in parallel", () => {
  assert.equal(selectDeliveryChannel({ preferredChannel: "web_push", hasActiveApnsToken: true, hasActiveWebPushSub: true }), "web_push");
  assert.equal(selectDeliveryChannel({ preferredChannel: "apns", hasActiveApnsToken: true, hasActiveWebPushSub: true }), "apns");
  assert.equal(selectDeliveryChannel({ preferredChannel: "apns", hasActiveApnsToken: false, hasActiveWebPushSub: true }), "web_push");
  assert.equal(selectDeliveryChannel({ preferredChannel: "none", hasActiveApnsToken: true, hasActiveWebPushSub: true }), "none");
});

test("HY11: Web Push response classifier deactivates 404/410, honors Retry-After 429, redacts secrets", () => {
  assert.equal(classifyWebPushResponse(201).action, "accepted");
  assert.equal(classifyWebPushResponse(410).action, "deactivate");
  assert.equal(classifyWebPushResponse(404).action, "deactivate");
  assert.equal(classifyWebPushResponse(401).action, "config_error");
  const r429 = classifyWebPushResponse(429, "120", 1);
  assert.equal(r429.action, "retry");
  assert.equal(r429.retryAfterSeconds, 120);
  const r503 = classifyWebPushResponse(503, null, 3);
  assert.equal(r503.action, "retry");
  assert.equal(r503.retryAfterSeconds, 60);

  const rawErr = "Failed push to https://web.push.apple.com/secret-token with p256dh=ABCDEF1234567890 auth=XYZ987654321";
  const redacted = redactPushSecrets(rawErr);
  assert.equal(redacted.includes("secret-token"), false);
  assert.equal(redacted.includes("ABCDEF1234567890"), false);
  assert.ok(redacted.includes("[PUSH_ENDPOINT_REDACTED]"));
});

test("HY08: Discreet Web Push payload contains opaque ref only & VAPID generator creates valid keys", () => {
  const payload = buildDiscreetWebPushPayload({
    eventType: "moment",
    opaqueRefId: "opaque-123",
    logicalEventId: "moment:opaque-123",
    deepLink: "ustwo://moment/opaque-123",
  });
  assert.equal(payload.title, "UsTwo");
  assert.equal(payload.ref, "opaque-123");
  assert.equal(payload.deepLink, "ustwo://moment/opaque-123");

  const pair = generateVapidKeyPair();
  assert.ok(pair.publicKey.length >= 85);
  assert.ok(pair.privateKey.length >= 42);
  const cfg = checkWebPushConfig({
    VAPID_SUBJECT: "mailto:test@example.com",
    VAPID_PUBLIC_KEY: pair.publicKey,
    VAPID_PRIVATE_KEY: pair.privateKey,
    NOTIFY_ORIGIN: "https://ustwo-notify.pages.dev",
  });
  assert.equal(cfg.ok, true);
});
