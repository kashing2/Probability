#!/usr/bin/env bash
# Builds for the iOS Simulator and runs the unit and UI tests.
# Usage: build-simulator.sh [--build-only]
# ONLY_TEST=StrikeARUITests/SmokeTests/testName runs one test, three times.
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
# A freshly started Simulator is busy with itself for minutes, and apps opened then are late or stay in the background.
xcrun simctl bootstatus "$SIMULATOR" -b || true
for _ in $(seq 1 24); do
  LOAD="$(sysctl -n vm.loadavg | awk '{print int($2)}')"
  echo "$(date -u +%T) load $LOAD"
  [[ "$LOAD" -lt 6 ]] && break
  sleep 10
done
# Hosted Simulators sometimes hang for a minute. Whatever failed runs once more, and is reported below.
ONLY=(-retry-tests-on-failure -test-iterations 2)
[[ -n "${ONLY_TEST:-}" ]] && ONLY=("-only-testing:$ONLY_TEST" -test-iterations 3)
rm -rf build/TestResults.xcresult
# Shows afterwards whether a test that timed out had a stalled Mac or a stalled app.
rm -f build/mac-load.log
(while true; do
  { date -u +%T; uptime; ps -Aceo pcpu,pmem,comm -r | head -7; } >> build/mac-load.log 2>&1 || true
  sleep 15
done) &
LOAD_PID=$!
trap 'kill "$LOAD_PID" 2>/dev/null || true' EXIT
xcodebuild test-without-building "${COMMON[@]}" ${ONLY[@]+"${ONLY[@]}"} \
  -resultBundlePath build/TestResults.xcresult 2>&1 | tee build/simulator-test.log
# Only reached when everything passed in the end.
grep -E "^Test Case .* failed \(" build/simulator-test.log | sort -u | sed 's/^/::warning title=Passed only when repeated::/' || true
