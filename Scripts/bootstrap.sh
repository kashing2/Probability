#!/usr/bin/env bash
# Installs the pinned build tools into .tools/. macOS only; safe to run repeatedly.
set -euo pipefail
cd "$(dirname "$0")/.."

XCODEGEN_VERSION="2.46.0"
# Set once a trusted build has printed it; bootstrap then refuses anything else.
XCODEGEN_SHA256=""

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
  echo "xcodegen.zip sha256: $ACTUAL"
  if [[ -n "$XCODEGEN_SHA256" && "$ACTUAL" != "$XCODEGEN_SHA256" ]]; then
    echo "Checksum mismatch for XcodeGen $XCODEGEN_VERSION" >&2
    exit 1
  fi
  unzip -q -o "$ZIP" -d ".tools/xcodegen-$XCODEGEN_VERSION"
  rm "$ZIP"
fi
ln -sf "../$BIN" .tools/xcodegen
.tools/xcodegen --version
