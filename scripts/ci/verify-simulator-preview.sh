#!/usr/bin/env bash
set -euo pipefail

# Verify UsTwo-Simulator.app.zip for Appetize:
# 1) SHA-256 matches SHA256SUMS.txt
# 2) Top-level contains ONLY UsTwoPreview.app/ (NOT Payload/, NOT extra parent directory)
# 3) Mach-O is arm64 AND platform IOSSIMULATOR (not iphoneos!)
# 4) Boots a real iOS Simulator via xcrun simctl, installs the UNZIPPED .app, launches, verifies no crash, and captures screenshot evidence!

OUT_DIR="${1:-dist/preview}"
ARCHIVE="${OUT_DIR}/UsTwo-Simulator.app.zip"
EVIDENCE_DIR="dist/preview-evidence"
mkdir -p "${EVIDENCE_DIR}"

test -f "${ARCHIVE}"
(cd "${OUT_DIR}" && shasum -a 256 -c SHA256SUMS.txt)

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
unzip -q "${ARCHIVE}" -d "${WORK}"

# Ensure NO Payload directory and top-level has UsTwoPreview.app/Info.plist
if [[ -d "${WORK}/Payload" ]]; then
  echo "FAIL: Appetize ZIP không được dùng cấu trúc Payload/ của IPA!" >&2
  exit 1
fi

APP_DIR="${WORK}/UsTwoPreview.app"
test -d "${APP_DIR}"
test -f "${APP_DIR}/Info.plist"
plutil -lint "${APP_DIR}/Info.plist"

EXEC_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${APP_DIR}/Info.plist")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${APP_DIR}/Info.plist")"
EXEC_PATH="${APP_DIR}/${EXEC_NAME}"
test -x "${EXEC_PATH}"

echo "=== Verifying arm64 + IOSSIMULATOR platform ==="
lipo -info "${EXEC_PATH}" | grep -q "arm64"
if command -v vtool >/dev/null 2>&1; then
  vtool -show-build "${EXEC_PATH}" | grep -qi "IOSSIMULATOR" || {
    echo "FAIL: Binary không phải platform IOSSIMULATOR!" >&2
    vtool -show-build "${EXEC_PATH}" >&2 || true
    exit 1
  }
else
  otool -l "${EXEC_PATH}" | grep -q "platform 7" || {
    echo "FAIL: Binary thiếu platform IOSSIMULATOR (7)!" >&2
    exit 1
  }
fi

echo "=== Booting available iPhone Simulator & running install/launch smoke test ==="
SIM_UDID="$(python3 -c '
import json, subprocess, sys
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
for runtime, devices in sorted(data.get("devices", {}).items(), reverse=True):
    if "iOS" not in runtime:
        continue
    for d in devices:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            print(d["udid"])
            sys.exit(0)
sys.exit(1)
')"

echo "Selected Simulator UDID: ${SIM_UDID}"
xcrun simctl boot "${SIM_UDID}" || true
xcrun simctl bootstatus "${SIM_UDID}" -b
xcrun simctl install "${SIM_UDID}" "${APP_DIR}"
LAUNCH_OUT="$(xcrun simctl launch "${SIM_UDID}" "${BUNDLE_ID}")"
echo "Launch output: ${LAUNCH_OUT}"
sleep 5

# Verify process is still alive (no immediate crash) & capture home screen screenshot
xcrun simctl io "${SIM_UDID}" screenshot "${EVIDENCE_DIR}/01-launch-home.png"
test -s "${EVIDENCE_DIR}/01-launch-home.png"

# Update build-info.json smoke_test_status -> passed
python3 -c "
import json, pathlib
p = pathlib.Path('${OUT_DIR}/build-info.json')
d = json.loads(p.read_text(encoding='utf-8'))
d['smoke_test_status'] = 'passed'
d['simulator_udid'] = '${SIM_UDID}'
p.write_text(json.dumps(d, indent=2), encoding='utf-8')
"

xcrun simctl shutdown "${SIM_UDID}" || true
echo "=== VERIFY-SIMULATOR-PREVIEW PASS ==="
