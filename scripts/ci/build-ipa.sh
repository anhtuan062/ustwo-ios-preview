#!/usr/bin/env bash
set -euo pipefail

# Build unsigned Release IPA for real iPhone (iphoneos arm64) for SideStore re-signing.
# Usage: bash scripts/ci/build-ipa.sh [core|full] [build_number] [commit_sha]

VARIANT="${1:-core}"
BUILD_NUMBER="${2:-1}"
COMMIT_SHA="${3:-$(git rev-parse HEAD 2>/dev/null || echo 'local')}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IOS_DIR="${ROOT_DIR}/ios"
OUT_DIR="${ROOT_DIR}/dist/${VARIANT}"
DERIVED="${IOS_DIR}/DerivedData-${VARIANT}"

case "${VARIANT}" in
  core)
    SCHEME="UsTwo-Core"
    CONFIG="CoreRelease"
    IPA_NAME="UsTwo-Core-unsigned.ipa"
    ;;
  full)
    SCHEME="UsTwo-Full"
    CONFIG="FullRelease"
    IPA_NAME="UsTwo-Full-unsigned.ipa"
    ;;
  *)
    echo "Variant không hợp lệ: ${VARIANT}. Chỉ hỗ trợ core hoặc full." >&2
    exit 1
    ;;
esac

mkdir -p "${OUT_DIR}"
cd "${IOS_DIR}"

echo "=== [1/4] Generating Xcode project via XcodeGen ==="
xcodegen generate --spec project.yml
xcodebuild -project UsTwo.xcodeproj -list

EXTRA_ARGS=()
if [[ -n "${USTWO_SUPABASE_URL:-}" ]]; then
  EXTRA_ARGS+=("USTWO_SUPABASE_URL=${USTWO_SUPABASE_URL}")
fi
if [[ -n "${USTWO_SUPABASE_PUBLISHABLE_KEY:-}" ]]; then
  EXTRA_ARGS+=("USTWO_SUPABASE_PUBLISHABLE_KEY=${USTWO_SUPABASE_PUBLISHABLE_KEY}")
fi

echo "=== [2/4] Building Release iphoneos (${SCHEME} / ${CONFIG}) ==="
xcodebuild \
  -project UsTwo.xcodeproj \
  -scheme "${SCHEME}" \
  -configuration "${CONFIG}" \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "${DERIVED}" \
  CURRENT_PROJECT_VERSION="${BUILD_NUMBER}" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} \
  build

echo "=== [3/4] Resolving exact TARGET_BUILD_DIR + FULL_PRODUCT_NAME ==="
BUILD_SETTINGS="$(xcodebuild \
  -project UsTwo.xcodeproj \
  -scheme "${SCHEME}" \
  -configuration "${CONFIG}" \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "${DERIVED}" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  -showBuildSettings)"

TARGET_BUILD_DIR="$(awk -F ' = ' '/ TARGET_BUILD_DIR = / && !seen {print $2; seen=1}' <<< "${BUILD_SETTINGS}")"
FULL_PRODUCT_NAME="$(awk -F ' = ' '/ FULL_PRODUCT_NAME = / && !seen {print $2; seen=1}' <<< "${BUILD_SETTINGS}")"
SDK_NAME="$(awk -F ' = ' '/ SDK_NAME = / && !seen {print $2; seen=1}' <<< "${BUILD_SETTINGS}")"
DEPLOY_TARGET="$(awk -F ' = ' '/ IPHONEOS_DEPLOYMENT_TARGET = / && !seen {print $2; seen=1}' <<< "${BUILD_SETTINGS}")"
APP_PATH="${TARGET_BUILD_DIR}/${FULL_PRODUCT_NAME}"

if [[ ! -f "${APP_PATH}/Info.plist" ]]; then
  echo "Không tìm thấy Info.plist tại APP_PATH=${APP_PATH}" >&2
  exit 1
fi

echo "=== [4/4] Packaging ${IPA_NAME} with ditto + zip ==="
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT

mkdir -p "${STAGE}/Payload"
ditto "${APP_PATH}" "${STAGE}/Payload/UsTwo.app"

IPA_PATH="${OUT_DIR}/${IPA_NAME}"
rm -f "${IPA_PATH}"
(cd "${STAGE}" && /usr/bin/zip -qry "${IPA_PATH}" Payload)
unzip -t "${IPA_PATH}" >/dev/null

SHA256="$(shasum -a 256 "${IPA_PATH}" | awk '{print $1}')"
printf '%s  %s\n' "${SHA256}" "${IPA_NAME}" > "${OUT_DIR}/SHA256SUMS.txt"

cat > "${OUT_DIR}/build-info.json" <<EOF
{
  "app": "UsTwo",
  "variant": "${VARIANT}",
  "scheme": "${SCHEME}",
  "configuration": "${CONFIG}",
  "marketing_version": "2.0.0",
  "build_number": "${BUILD_NUMBER}",
  "commit_sha": "${COMMIT_SHA}",
  "sdk": "${SDK_NAME}",
  "deployment_target": "${DEPLOY_TARGET}",
  "signed": false,
  "ipa_filename": "${IPA_NAME}",
  "sha256": "${SHA256}"
}
EOF

echo "Đóng gói thành công ${IPA_PATH} (SHA-256: ${SHA256})"
