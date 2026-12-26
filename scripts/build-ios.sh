#!/usr/bin/env bash
set -euo pipefail

FLAVOR="${1:-core}"     # core | full
MODE="${2:-sim}"        # sim | test | archive
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IOS_DIR="${ROOT_DIR}/ios"

"${ROOT_DIR}/scripts/generate-xcode-project.sh"

if [[ "${FLAVOR}" == "full" ]]; then
  SCHEME="UsTwo-Full"
  CONFIG_DEBUG="FullDebug"
  CONFIG_RELEASE="FullRelease"
else
  SCHEME="UsTwo-Core"
  CONFIG_DEBUG="CoreDebug"
  CONFIG_RELEASE="CoreRelease"
fi

cd "${IOS_DIR}"

case "${MODE}" in
  sim)
    xcodebuild -project UsTwo.xcodeproj \
      -scheme "${SCHEME}" \
      -configuration "${CONFIG_DEBUG}" \
      -destination 'generic/platform=iOS Simulator' \
      CODE_SIGNING_ALLOWED=NO \
      build
    ;;
  test)
    xcodebuild -project UsTwo.xcodeproj \
      -scheme UsTwoTests \
      -configuration CoreDebug \
      -destination 'platform=iOS Simulator,name=iPhone 16' \
      CODE_SIGNING_ALLOWED=NO \
      test
    ;;
  archive)
    if [[ ! -f "${IOS_DIR}/Config/Secrets.xcconfig" ]]; then
      echo "Thiếu ios/Config/Secrets.xcconfig. Sao chép từ Secrets.xcconfig.example và điền USTWO_DEVELOPMENT_TEAM." >&2
      exit 1
    fi
    ARCHIVE_PATH="${IOS_DIR}/build/UsTwo-${FLAVOR}.xcarchive"
    xcodebuild -project UsTwo.xcodeproj \
      -scheme "${SCHEME}" \
      -configuration "${CONFIG_RELEASE}" \
      -destination 'generic/platform=iOS' \
      -archivePath "${ARCHIVE_PATH}" \
      archive
    echo "Đã tạo archive tại ${ARCHIVE_PATH}."
    if [[ -f "${IOS_DIR}/Config/ExportOptions.plist" ]]; then
      xcodebuild -exportArchive \
        -archivePath "${ARCHIVE_PATH}" \
        -exportPath "${IOS_DIR}/build/export-${FLAVOR}" \
        -exportOptionsPlist "${IOS_DIR}/Config/ExportOptions.plist"
      echo "Đã export IPA tại ${IOS_DIR}/build/export-${FLAVOR}"
    else
      echo "Bỏ qua exportArchive vì chưa có ios/Config/ExportOptions.plist (dùng mẫu ExportOptions-AdHoc.plist.example)."
    fi
    ;;
  *)
    echo "Usage: $0 [core|full] [sim|test|archive]" >&2
    exit 1
    ;;
esac
