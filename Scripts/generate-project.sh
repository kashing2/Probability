#!/usr/bin/env bash
# Generates StrikeAR.xcodeproj from project.yml.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -x .tools/xcodegen ]] || Scripts/bootstrap.sh
.tools/xcodegen generate --spec project.yml
