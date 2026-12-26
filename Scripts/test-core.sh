#!/usr/bin/env bash
# Runs the platform-independent game-logic tests. Works on Linux and macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
swift test --package-path Packages/StrikeCore "$@"
