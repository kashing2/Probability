#!/usr/bin/env bash
# Builds for the iOS Simulator and runs the unit and UI tests.
# Usage: build-simulator.sh [--build-only]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
SIMULATOR="${SIMULATOR:-iPhone 17 Pro Max}"
# Older devices are supported but not preinstalled with Xcode.
if ! xcrun simctl list devices available | grep -qF "    $SIMULATOR ("; then
  xcrun simctl create "$SIMULATOR" "$SIMULATOR"
fi
COMMON=(-project StrikeAR.xcodeproj -scheme StrikeAR -configuration Debug
  -destination "platform=iOS Simulator,name=$SIMULATOR"
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO)

xcodebuild build-for-testing "${COMMON[@]}" 2>&1 | tee build/simulator-build.log
[[ "${1:-}" == "--build-only" ]] && exit 0
rm -rf build/TestResults.xcresult
xcodebuild test-without-building "${COMMON[@]}" \
  -resultBundlePath build/TestResults.xcresult 2>&1 | tee build/simulator-test.log
