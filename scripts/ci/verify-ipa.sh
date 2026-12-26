#!/usr/bin/env bash
set -euo pipefail

# Verify unsigned IPA structure, Mach-O arm64 + iOS platform (NOT simulator!),
# extension separation (Core has 0 .appex, Full has WidgetKit .appex), zero secrets, and SHA-256.
# Usage: bash scripts/ci/verify-ipa.sh [core|full] [dist_dir]

VARIANT="${1:-core}"
DIST_DIR="${2:-dist/${VARIANT}}"

if [[ "${VARIANT}" == "full" ]]; then
  IPA_NAME="UsTwo-Full-unsigned.ipa"
else
  IPA_NAME="UsTwo-Core-unsigned.ipa"
fi

IPA_PATH="${DIST_DIR}/${IPA_NAME}"
SUM_PATH="${DIST_DIR}/SHA256SUMS.txt"

test -f "${IPA_PATH}"
test -f "${SUM_PATH}"

echo "=== [1/5] Verify SHA-256 ==="
(cd "${DIST_DIR}" && shasum -a 256 -c SHA256SUMS.txt)

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
unzip -q "${IPA_PATH}" -d "${WORK}"

APP_DIR="${WORK}/Payload/UsTwo.app"
test -d "${APP_DIR}"
test -f "${APP_DIR}/Info.plist"

# Ensure exactly one .app inside Payload
APP_COUNT="$(find "${WORK}/Payload" -maxdepth 1 -name '*.app' | wc -l | tr -d ' ')"
if [[ "${APP_COUNT}" != "1" ]]; then
  echo "FAIL: Payload phải chứa đúng 1 .app, thực tế: ${APP_COUNT}" >&2
  exit 1
fi

echo "=== [2/5] Verify Info.plist metadata ==="
plutil -lint "${APP_DIR}/Info.plist"
EXEC_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${APP_DIR}/Info.plist")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${APP_DIR}/Info.plist")"
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "${APP_DIR}/Info.plist")"
EXEC_PATH="${APP_DIR}/${EXEC_NAME}"

test -x "${EXEC_PATH}"
echo "Bundle ID: ${BUNDLE_ID} | Executable: ${EXEC_NAME} | MinimumOS: ${MIN_OS}"
for required_key in NSCameraUsageDescription NSMicrophoneUsageDescription NSLocationWhenInUseUsageDescription CFBundleURLTypes UILaunchScreen USTWO_SUPABASE_URL; do
  /usr/libexec/PlistBuddy -c "Print :${required_key}" "${APP_DIR}/Info.plist" >/dev/null || {
    echo "FAIL: Thiếu khóa bắt buộc ${required_key} trong Info.plist!" >&2
    exit 1
  }
done

echo "=== [3/5] Verify Mach-O arm64 AND iOS platform (not Simulator) ==="
verify_ios_macho() {
  local bin="$1"
  lipo -info "${bin}" | grep -q "arm64" || { echo "FAIL: Thiếu kiến trúc arm64 trong ${bin}" >&2; exit 1; }
  if command -v vtool >/dev/null 2>&1; then
    vtool -show-build "${bin}" | grep -qi "platform IOS" || {
      echo "FAIL: ${bin} không phải nền tảng iOS (có thể nhầm Simulator)" >&2
      vtool -show-build "${bin}" >&2 || true
      exit 1
    }
  else
    otool -l "${bin}" | grep -q "platform 2" || { echo "FAIL: ${bin} thiếu platform IOS (2)" >&2; exit 1; }
  fi
}

verify_ios_macho "${EXEC_PATH}"

echo "=== [4/5] Verify Core vs Full WidgetKit extension ==="
APPEX_LIST="$(find "${APP_DIR}/PlugIns" -maxdepth 1 -name '*.appex' 2>/dev/null || true)"
if [[ "${VARIANT}" == "core" ]]; then
  if [[ -n "${APPEX_LIST}" ]]; then
    echo "FAIL: Bản Core không được chứa .appex nhưng tìm thấy: ${APPEX_LIST}" >&2
    exit 1
  fi
  echo "PASS: Bản Core không chứa app extension."
else
  WIDGET_APPEX="${APP_DIR}/PlugIns/UsTwoWidgets.appex"
  test -d "${WIDGET_APPEX}"
  test -f "${WIDGET_APPEX}/Info.plist"
  EXT_POINT="$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "${WIDGET_APPEX}/Info.plist")"
  if [[ "${EXT_POINT}" != "com.apple.widgetkit-extension" ]]; then
    echo "FAIL: Extension point không phải WidgetKit: ${EXT_POINT}" >&2
    exit 1
  fi
  WIDGET_EXEC="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${WIDGET_APPEX}/Info.plist")"
  verify_ios_macho "${WIDGET_APPEX}/${WIDGET_EXEC}"
  echo "PASS: Bản Full chứa UsTwoWidgets.appex (WidgetKit, iOS arm64)."
fi

echo "=== [5/5] Check for leaked sensitive files or Preview artifacts inside IPA ==="
LEAKS="$(find "${APP_DIR}" \( -name '.env' -o -name '*.p8' -o -name '*.p12' -o -name '*.mobileprovision' -o -name '*Secrets.xcconfig' -o -name '*Preview*' \) || true)"
if [[ -n "${LEAKS}" ]]; then
  echo "FAIL: Phát hiện tệp nhạy cảm hoặc tệp Preview trong IPA phát hành: ${LEAKS}" >&2
  exit 1
fi
if strings "${EXEC_PATH}" | grep -q "preview_control_pill"; then
  echo "FAIL: Phát hiện mã Preview (USTWO_PREVIEW) lọt vào IPA Core/Full!" >&2
  exit 1
fi

echo "=== VERIFY-IPA PASS (${IPA_NAME}) ==="
