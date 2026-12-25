#!/usr/bin/env bash
set -euo pipefail

# Build & verify UsTwo-Companions bundle on Linux (Scriptable UsTwoPhoto.js + UsTwo Notify static PWA + docs + SHA256SUMS)
# Zero secrets, zero VAPID private keys, zero personal tokens.

BUILD_NUMBER="${1:-1}"
COMMIT_SHA="${2:-$(git rev-parse HEAD 2>/dev/null || echo 'local')}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${ROOT_DIR}/dist/companions"
STAGE="${OUT_DIR}/UsTwo-Companions"

rm -rf "${OUT_DIR}"
mkdir -p "${STAGE}/scriptable" "${STAGE}/notify-pwa" "${STAGE}/docs"

cp "${ROOT_DIR}/scriptable/UsTwoPhoto.js" "${STAGE}/scriptable/"
cp "${ROOT_DIR}/scriptable/config.example.json" "${STAGE}/scriptable/"
cp -R "${ROOT_DIR}/web/notify/." "${STAGE}/notify-pwa/"
cp "${ROOT_DIR}/docs/WIDGETS-AND-NOTIFY.md" "${STAGE}/docs/" 2>/dev/null || true
cp "${ROOT_DIR}/docs/WINDOWS-SIDESTORE.md" "${STAGE}/docs/" 2>/dev/null || true

# Validate manifest JSON & JS syntax
node --check "${STAGE}/notify-pwa/app.js"
node --check "${STAGE}/notify-pwa/sw.js"
python3 -c "
import json, pathlib
m = json.loads(pathlib.Path('${STAGE}/notify-pwa/manifest.webmanifest').read_text(encoding='utf-8'))
assert m['display'] == 'standalone'
assert m['id'] and m['scope'] and m['start_url']
for icon in m['icons']:
    assert (pathlib.Path('${STAGE}/notify-pwa') / icon['src']).is_file()
print('Manifest & icons check PASS')
"

# Ensure zero real secrets inside scriptable/ and notify-pwa/ runtime files
if grep -rnE "BEGIN (EC |RSA )?PRIVATE KEY|eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9\.[A-Za-z0-9_-]{30,}" "${STAGE}/scriptable" "${STAGE}/notify-pwa" >/dev/null 2>&1; then
  echo "FAIL: Phát hiện khóa bí mật trong gói Companions!" >&2
  exit 1
fi

cat > "${STAGE}/build-info.json" <<EOF
{
  "bundle": "UsTwo-Companions",
  "build_number": "${BUILD_NUMBER}",
  "commit_sha": "${COMMIT_SHA}",
  "contents": ["scriptable/UsTwoPhoto.js", "notify-pwa/", "docs/"],
  "deployed_https": false
}
EOF

(cd "${OUT_DIR}" && zip -qry "UsTwo-Companions.zip" "UsTwo-Companions")
(cd "${OUT_DIR}" && sha256sum UsTwo-Companions.zip > SHA256SUMS.txt)
rm -rf "${STAGE}"
echo "Built ${OUT_DIR}/UsTwo-Companions.zip successfully."
cat "${OUT_DIR}/SHA256SUMS.txt"
