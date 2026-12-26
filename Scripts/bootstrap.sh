#!/usr/bin/env bash
# Installs the pinned build tools into .tools/. macOS only; safe to run repeatedly.
set -euo pipefail
cd "$(dirname "$0")/.."

XCODEGEN_VERSION="2.46.0"
# Update together with the version: shasum -a 256 of the release's xcodegen.zip.
XCODEGEN_SHA256="4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806"

if [[ "$(uname)" != "Darwin" ]]; then
  echo "bootstrap.sh installs macOS tools. On Linux run Scripts/test-core.sh instead." >&2
  exit 1
fi

BIN=".tools/xcodegen-$XCODEGEN_VERSION/xcodegen/bin/xcodegen"
if [[ ! -x "$BIN" ]]; then
  mkdir -p ".tools/xcodegen-$XCODEGEN_VERSION"
  ZIP=".tools/xcodegen-$XCODEGEN_VERSION.zip"
  curl -fsSL --retry 3 -o "$ZIP" \
    "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip"
  ACTUAL="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
  if [[ "$ACTUAL" != "$XCODEGEN_SHA256" ]]; then
    echo "Checksum mismatch for XcodeGen $XCODEGEN_VERSION: got $ACTUAL" >&2
    rm "$ZIP"
    exit 1
  fi
  unzip -q -o "$ZIP" -d ".tools/xcodegen-$XCODEGEN_VERSION"
  rm "$ZIP"
fi
# A wrapper, not a symlink: XcodeGen finds its setting presets relative to its own path.
printf '#!/bin/sh\nexec "%s" "$@"\n' "$(pwd)/$BIN" > .tools/xcodegen
chmod +x .tools/xcodegen
.tools/xcodegen --version
