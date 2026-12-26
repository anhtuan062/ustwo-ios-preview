#!/usr/bin/env node
/**
 * Generate a VAPID P-256 (prime256v1) ECDSA keypair ONCE for UsTwo Web Push.
 * Uses Node.js built-in crypto (zero external dependencies).
 * Prints keys to stdout ONLY — never writes private keys to the repository!
 */
import crypto from "node:crypto";

function toBase64Url(buf) {
  return buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

export function generateVapidKeyPair() {
  const { publicKey, privateKey } = crypto.generateKeyPairSync("ec", {
    namedCurve: "prime256v1",
  });
  const pubJwk = publicKey.export({ format: "jwk" });
  const privJwk = privateKey.export({ format: "jwk" });

  // Uncompressed 65-byte EC point (0x04 || x || y) per RFC 8292
  const x = Buffer.from(pubJwk.x, "base64url");
  const y = Buffer.from(pubJwk.y, "base64url");
  const uncompressedPub = Buffer.concat([Buffer.from([0x04]), x, y]);
  const privRaw = Buffer.from(privJwk.d, "base64url");

  return {
    publicKey: toBase64Url(uncompressedPub),
    privateKey: toBase64Url(privRaw),
  };
}

if (process.argv[1]?.endsWith("generate-vapid.mjs")) {
  const pair = generateVapidKeyPair();
  console.log("# Lưu các giá trị dưới đây vào Supabase Edge Function Secrets (KHÔNG commit vào Git):");
  console.log(`VAPID_SUBJECT=mailto:admin@example.com`);
  console.log(`VAPID_PUBLIC_KEY=${pair.publicKey}`);
  console.log(`VAPID_PRIVATE_KEY=${pair.privateKey}`);
  console.log(`NOTIFY_ORIGIN=https://your-ustwo-notify.pages.dev`);
}
