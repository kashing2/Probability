#!/usr/bin/env bash
# Writes the UI tests' Simulator screenshots to the log as base64 JPEGs, one block per picture:
#   SCREENSHOT-BEGIN <name> / data / SCREENSHOT-END
# They can then be reviewed where artifacts cannot be downloaded.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d build/TestResults.xcresult ]] || { echo "No test results."; exit 0; }
rm -rf build/screenshots
xcrun xcresulttool export attachments --path build/TestResults.xcresult --output-path build/screenshots >/dev/null
python3 - <<'PY' | while IFS=$'\t' read -r file name; do
import json
for test in json.load(open("build/screenshots/manifest.json")):
    for item in test["attachments"]:
        if item["exportedFileName"].endswith((".png", ".jpeg", ".jpg", ".heic")):
            print(item["exportedFileName"], item["suggestedHumanReadableName"].replace(" ", "-"), sep="\t")
PY
  sips -Z 1000 -s format jpeg -s formatOptions 55 "build/screenshots/$file" --out build/screenshots/small.jpg >/dev/null
  echo "SCREENSHOT-BEGIN $name"
  base64 -b 4000 -i build/screenshots/small.jpg
  echo "SCREENSHOT-END"
done
