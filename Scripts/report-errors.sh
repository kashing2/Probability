#!/usr/bin/env bash
# Turns compiler and test failures from build/*.log into GitHub annotations.
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)/"
if [[ -f build/mac-load.log ]]; then
  echo "::group::Load on the Mac during the tests"
  cat build/mac-load.log
  echo "::endgroup::"
fi
for crash in $(ls -t "$HOME"/Library/Logs/DiagnosticReports/StrikeAR*.ips 2>/dev/null | head -3); do
  echo "::group::Crash report $(basename "$crash")"
  head -c 12000 "$crash"
  echo
  echo "::endgroup::"
done
ERRORS="$(cat build/*.log 2>/dev/null \
  | grep -E '^(/|error:|xcodebuild: error|.*: error:|.*Fatal error)' | grep -E 'error' \
  | sort -u | head -80)"
[[ -n "$ERRORS" ]] || exit 0
# GitHub shows only ten annotations per step, so the first one lists everything.
ALL="${ERRORS//"$ROOT"/}"
ALL="${ALL//%/%25}"
echo "::error title=All errors::${ALL//$'\n'/%0A}"
head -9 <<< "$ERRORS" | while IFS= read -r line; do
    line="${line#"$ROOT"}"
    if [[ "$line" =~ ^([^:]+):([0-9]+):([0-9]+:)?\ *(fatal\ )?error:\ *(.*)$ ]]; then
      echo "::error file=${BASH_REMATCH[1]},line=${BASH_REMATCH[2]}::${BASH_REMATCH[5]}"
    else
      echo "::error::$line"
    fi
  done
exit 0
