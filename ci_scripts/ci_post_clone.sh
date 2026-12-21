#!/bin/bash
# Xcode Cloud runs this right after cloning. Vitalwire.xcodeproj is not in the repository (it is generated
# from project.yml), so install XcodeGen (pinned version, hash-checked) and generate the project here
set -euo pipefail

XCODEGEN_VERSION="2.48.0"
XCODEGEN_SHA256="620c9f0dc10849f94728ab5df52d225ebab8187439dd6fee1925e59e80dff892"

tmp="$(mktemp -d)"
curl -fsSL -o "$tmp/xcodegen.zip" \
  "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip"
echo "$XCODEGEN_SHA256  $tmp/xcodegen.zip" | shasum -a 256 -c -
unzip -q "$tmp/xcodegen.zip" -d "$tmp"

cd "$CI_PRIMARY_REPOSITORY_PATH"
"$tmp/xcodegen/bin/xcodegen" generate
