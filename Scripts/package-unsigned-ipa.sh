#!/usr/bin/env bash
# Packs the unsigned device build into build/unsigned/StrikeAR-unsigned.ipa.
# iPhones refuse this file until it is signed with your own certificate or Apple ID.
# Run Scripts/build-device.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${1:-build/DerivedData/Build/Products/Release-iphoneos/StrikeAR.app}"
[[ -f "$APP/Info.plist" && -f "$APP/StrikeAR" ]] || { echo "error: no device build at $APP; run Scripts/build-device.sh" >&2; exit 1; }
OUT="$(pwd)/build/unsigned"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT" "$WORK/Payload"
cp -R "$APP" "$WORK/Payload/"
(cd "$WORK" && zip -qry "$OUT/StrikeAR-unsigned.ipa" Payload)
echo "Created build/unsigned/StrikeAR-unsigned.ipa. It must be signed before it can be installed."
