#!/usr/bin/env bash
set -euo pipefail

version="2.49.1"
archive="$RUNNER_TEMP/xcodegen-${version}.zip"
url="https://github.com/yonaskolb/XcodeGen/releases/download/${version}/xcodegen.zip"
expected_sha256="85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b"

curl --fail --location --retry 3 "$url" --output "$archive"
echo "${expected_sha256}  ${archive}" | shasum -a 256 -c -
unzip -q "$archive" -d "$RUNNER_TEMP"

sudo install -d /usr/local/bin /usr/local/share/xcodegen
sudo cp -R "$RUNNER_TEMP/xcodegen/bin/." /usr/local/bin/
sudo cp -R "$RUNNER_TEMP/xcodegen/share/xcodegen/." /usr/local/share/xcodegen/
xcodegen --version
