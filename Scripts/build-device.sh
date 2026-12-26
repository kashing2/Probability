#!/usr/bin/env bash
# Compiles the Release build for real devices without signing. Proves the ARKit code
# compiles; the product cannot be installed on an iPhone.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcodebuild build -project StrikeAR.xcodeproj -scheme StrikeAR -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee build/device-build.log
