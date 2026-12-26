#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IOS_DIR="${ROOT_DIR}/ios"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "XcodeGen chưa được cài. Cài bằng: brew install xcodegen" >&2
  exit 1
fi

cd "${IOS_DIR}"
xcodegen generate --spec project.yml
echo "Đã tạo thành công ${IOS_DIR}/UsTwo.xcodeproj với các scheme: UsTwo-Core, UsTwo-Full, UsTwoTests, UsTwoUITests"
