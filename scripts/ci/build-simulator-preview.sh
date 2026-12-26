#!/usr/bin/env bash
set -euo pipefail

# Build UsTwoPreview for iOS Simulator (arm64, IOSSIMULATOR) and package UsTwo-Simulator.app.zip for Appetize.
# Top-level inside ZIP MUST be UsTwoPreview.app/Info.plist (NO Payload/ wrapper!).

BUILD_NUMBER="${1:-1}"
COMMIT_SHA="${2:-$(git rev-parse HEAD 2>/dev/null || echo 'local')}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IOS_DIR="${ROOT_DIR}/ios"
OUT_DIR="${ROOT_DIR}/dist/preview"
DERIVED="${IOS_DIR}/DerivedData-Preview"

rm -rf "${OUT_DIR}"
mkdir -p "${OUT_DIR}"
cd "${IOS_DIR}"

echo "=== [1/4] Generating Xcode project via XcodeGen ==="
xcodegen generate --spec project.yml

echo "=== [2/4] Building UsTwoPreview for iphonesimulator (arm64) ==="
xcodebuild \
  -project UsTwo.xcodeproj \
  -scheme UsTwoPreview \
  -configuration Preview \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "${DERIVED}" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  CURRENT_PROJECT_VERSION="${BUILD_NUMBER}" \
  build

echo "=== [3/4] Resolving exact TARGET_BUILD_DIR + FULL_PRODUCT_NAME ==="
SETTINGS="$(xcodebuild \
  -project UsTwo.xcodeproj \
  -scheme UsTwoPreview \
  -configuration Preview \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "${DERIVED}" \
  -showBuildSettings)"

TARGET_BUILD_DIR="$(printf '%s\n' "${SETTINGS}" | awk -F ' = ' '/ TARGET_BUILD_DIR = /{print $2; exit}')"
FULL_PRODUCT_NAME="$(printf '%s\n' "${SETTINGS}" | awk -F ' = ' '/ FULL_PRODUCT_NAME = /{print $2; exit}')"
SDK_NAME="$(printf '%s\n' "${SETTINGS}" | awk -F ' = ' '/ SDK_NAME = /{print $2; exit}')"
DEPLOY_TARGET="$(printf '%s\n' "${SETTINGS}" | awk -F ' = ' '/ IPHONEOS_DEPLOYMENT_TARGET = /{print $2; exit}')"
BUNDLE_ID="$(printf '%s\n' "${SETTINGS}" | awk -F ' = ' '/ PRODUCT_BUNDLE_IDENTIFIER = /{print $2; exit}')"
APP_PATH="${TARGET_BUILD_DIR}/${FULL_PRODUCT_NAME}"

test -f "${APP_PATH}/Info.plist"

echo "=== [4/4] Packaging UsTwo-Simulator.app.zip (top-level .app) ==="
ARCHIVE="${OUT_DIR}/UsTwo-Simulator.app.zip"
test ! -e "${ARCHIVE}"
(
  cd "$(dirname "${APP_PATH}")"
  /usr/bin/zip -qry "${ARCHIVE}" "$(basename "${APP_PATH}")"
)
unzip -t "${ARCHIVE}" >/dev/null

SHA256="$(shasum -a 256 "${ARCHIVE}" | awk '{print $1}')"
printf '%s  %s\n' "${SHA256}" "UsTwo-Simulator.app.zip" > "${OUT_DIR}/SHA256SUMS.txt"

cat > "${OUT_DIR}/build-info.json" <<EOF
{
  "app": "UsTwo Preview",
  "scheme": "UsTwoPreview",
  "configuration": "Preview",
  "bundle_id": "${BUNDLE_ID}",
  "build_number": "${BUILD_NUMBER}",
  "commit_sha": "${COMMIT_SHA}",
  "sdk": "${SDK_NAME}",
  "arch": "arm64",
  "platform": "IOSSIMULATOR",
  "minimum_ios": "${DEPLOY_TARGET}",
  "archive": "UsTwo-Simulator.app.zip",
  "sha256": "${SHA256}",
  "smoke_test_status": "pending"
}
EOF

cp -f "${ROOT_DIR}/docs/APPETIZE-WINDOWS.md" "${OUT_DIR}/APPETIZE-WINDOWS.md"
echo "Packaged ${ARCHIVE} (SHA-256: ${SHA256})"
