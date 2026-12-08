#!/bin/bash
# App Store screenshots on the 6.9" simulator (1320 × 2868) → docs/app-store/screenshots/
#   scripts/screenshots.sh [simulator="iPhone 17 Pro Max"]
set -euo pipefail
cd "$(dirname "$0")/.."
SIM="${1:-iPhone 17 Pro Max}"
OUT=docs/app-store/screenshots
RESULT=.build/screenshots-$(date +%s).xcresult
scripts/seed-simulator.sh "$SIM"
# Clean status bar: 9:41, full battery and signal.
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiBars 3
xcodegen -q
TEST_RUNNER_MEMORI_SCREENSHOTS=1 xcodebuild -project Memori.xcodeproj -scheme Memori \
  -destination "platform=iOS Simulator,name=$SIM" -derivedDataPath .build/dd-shots \
  -resultBundlePath "$RESULT" -only-testing:MemoriUITests/ScreenshotTests test > .build/screenshots.log 2>&1 \
  || { grep -E "error:|failed" .build/screenshots.log; exit 1; }
rm -rf "$OUT" && mkdir -p "$OUT"
TMP=$(mktemp -d)
xcrun xcresulttool export attachments --path "$RESULT" --output-path "$TMP" >/dev/null
python3 - "$TMP" "$OUT" <<'PY'
import json, shutil, sys, os
src, out = sys.argv[1], sys.argv[2]
for test in json.load(open(os.path.join(src, "manifest.json"))):
    for a in test["attachments"]:
        if a["exportedFileName"].endswith(".png"):
            name = a["suggestedHumanReadableName"].split("_")[0]
            shutil.copy(os.path.join(src, a["exportedFileName"]), os.path.join(out, name + ".png"))
PY
sips -g pixelWidth -g pixelHeight "$OUT"/*.png | paste - - - | awk '{print $1, $3 "×" $5}'
