// Shared validation, MIME magic-byte inspection, quiet hours & privacy redaction for UsTwo Edge Functions.

export const MAX_MEDIA_BYTES = 25 * 1024 * 1024; // 25 MiB
export const MAX_VIDEO_SECONDS = 60;
export const MAX_VOICE_SECONDS = 180;

export const ALLOWED_MIME_TYPES = new Set([
  "image/jpeg",
  "image/png",
  "image/heic",
  "image/webp",
  "video/mp4",
  "video/quicktime",
  "audio/mp4",
  "audio/m4a",
  "audio/aac",
]);

/**
 * Verify actual file header magic bytes match declared MIME category.
 * Rejects spoofed executables/HTML/SVG disguised as images.
 */
export function detectMagicMime(bytes: Uint8Array): string | null {
  if (bytes.length < 12) return null;
  // JPEG: FF D8 FF
  if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    return "image/jpeg";
  }
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (
    bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 &&
    bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a
  ) {
    return "image/png";
  }
  // WebP: RIFF....WEBP
  if (
    bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50
  ) {
    return "image/webp";
  }
  // ISO BMFF (ftyp at offset 4): HEIC, MP4, MOV, M4A
  if (bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70) {
    const brand = String.fromCharCode(bytes[8], bytes[9], bytes[10], bytes[11]);
    if (["heic", "heix", "mif1", "msf1"].includes(brand)) return "image/heic";
    if (brand === "qt  ") return "video/quicktime";
    if (brand === "M4A ") return "audio/m4a";
    return "video/mp4";
  }
  // ADTS AAC: FF F1 or FF F9
  if (bytes[0] === 0xff && (bytes[1] === 0xf1 || bytes[1] === 0xf9)) {
    return "audio/aac";
  }
  return null;
}

export function validateMediaUpload(params: {
  declaredMime: string;
  byteSize: number;
  durationSeconds?: number | null;
  mediaKind: string;
  headerBytes?: Uint8Array;
}): { ok: boolean; error?: string } {
  if (!ALLOWED_MIME_TYPES.has(params.declaredMime)) {
    return { ok: false, error: "UNSUPPORTED_MIME_TYPE" };
  }
  if (!Number.isFinite(params.byteSize) || params.byteSize <= 0 || params.byteSize > MAX_MEDIA_BYTES) {
    return { ok: false, error: "MEDIA_SIZE_OUT_OF_LIMIT" };
  }
  if (params.mediaKind === "video" && (params.durationSeconds ?? 0) > MAX_VIDEO_SECONDS) {
    return { ok: false, error: "VIDEO_TOO_LONG" };
  }
  if (params.mediaKind === "voice" && (params.durationSeconds ?? 0) > MAX_VOICE_SECONDS) {
    return { ok: false, error: "VOICE_TOO_LONG" };
  }
  if (params.headerBytes) {
    const detected = detectMagicMime(params.headerBytes);
    if (!detected) {
      return { ok: false, error: "UNRECOGNIZED_FILE_SIGNATURE" };
    }
    const isCompatibleIso =
      (detected === "video/mp4" && ["video/mp4", "audio/mp4", "audio/m4a", "video/quicktime"].includes(params.declaredMime)) ||
      detected === params.declaredMime;
    if (!isCompatibleIso) {
      return { ok: false, error: `MIME_MISMATCH:${detected}` };
    }
  }
  return { ok: true };
}

/**
 * Check if current HH:MM falls inside [start, end) quiet hours (supports overnight wrap e.g. 23:00 -> 07:00).
 */
export function isWithinQuietHours(nowHHMM: string, startHHMM?: string | null, endHHMM?: string | null): boolean {
  if (!startHHMM || !endHHMM) return false;
  const toMins = (v: string) => {
    const [h, m] = v.split(":").map(Number);
    return h * 60 + m;
  };
  const now = toMins(nowHHMM);
  const start = toMins(startHHMM);
  const end = toMins(endHHMM);
  if (start === end) return false;
  if (start < end) {
    return now >= start && now < end;
  }
  return now >= start || now < end;
}

/**
 * Strip sensitive PII, coordinates, emails, and bearer tokens before logging errors.
 */
export function redactSensitiveError(raw: string): string {
  return raw
    .replace(/Bearer\s+[A-Za-z0-9._-]+/gi, "Bearer [REDACTED]")
    .replace(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, "[EMAIL_REDACTED]")
    .replace(/-?\d{1,2}\.\d{4,},\s*-?\d{1,3}\.\d{4,}/g, "[COORDS_REDACTED]")
    .slice(0, 240);
}
