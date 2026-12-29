export const uuidPattern = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export const maxThumbnailBytes = 512 * 1024;

export function formatDistance(meters: number): string {
  if (meters < 100) return "Cách bạn dưới 100 m";
  if (meters < 1000) return `Cách bạn ${Math.round(meters / 10) * 10} m`;
  return `Cách bạn ${(meters / 1000).toFixed(1).replace(".", ",")} km`;
}

// Thumbnail uploads use JPEG. Preserve the encoded scan while dropping metadata
// (including EXIF, XMP, ICC and comments), and reject oversized or malformed files.
export function safeThumbnail(bytes: Uint8Array): Uint8Array | null {
  if (bytes.length > maxThumbnailBytes || bytes[0] !== 0xff || bytes[1] !== 0xd8) return null;
  const output = new Uint8Array(bytes.length);
  output.set(bytes.subarray(0, 2));
  let written = 2;
  let offset = 2;
  let frame = false;
  let scan = false;
  while (offset + 1 < bytes.length) {
    const start = offset;
    if (bytes[offset++] !== 0xff) return null;
    while (bytes[offset] === 0xff) offset++;
    const marker = bytes[offset++];
    if (marker === 0xd9 && frame && scan) {
      output.set([0xff, 0xd9], written);
      return output.subarray(0, written + 2);
    }
    if (offset + 2 > bytes.length) return null;
    const length = bytes[offset] * 256 + bytes[offset + 1];
    const end = offset + length;
    if (length < 2 || end > bytes.length) return null;
    if (marker === 0xc0 || marker === 0xc2) {
      if (frame || length < 8 || bytes[offset + 2] !== 8) return null;
      const height = bytes[offset + 3] * 256 + bytes[offset + 4];
      const width = bytes[offset + 5] * 256 + bytes[offset + 6];
      if (!height || !width || Math.max(height, width) > 1200) return null;
      frame = true;
    } else if (![0xc4, 0xda, 0xdb, 0xdd, 0xfe].includes(marker) && !(marker >= 0xe0 && marker <= 0xef)) {
      return null;
    }
    offset = end;
    if (marker === 0xda) {
      if (!frame) return null;
      scan = true;
      while (offset + 1 < bytes.length) {
        if (bytes[offset++] !== 0xff) continue;
        const next = bytes[offset];
        if (next === 0 || (next >= 0xd0 && next <= 0xd7)) { offset++; continue; }
        offset--;
        break;
      }
    }
    if (marker !== 0xfe && !(marker >= 0xe0 && marker <= 0xef)) {
      output.set(bytes.subarray(start, offset), written);
      written += offset - start;
    }
  }
  return null;
}
