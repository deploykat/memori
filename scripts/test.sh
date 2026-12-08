#!/bin/bash
# Run everything: MemoriKit unit tests, then the UI suite on a freshly seeded simulator
# (retried once, since a first boot after erasing can drop the Photos prompt).
#   scripts/test.sh [simulator name or UDID]
set -uo pipefail
cd "$(dirname "$0")/.."
SIM="${1:-iPhone 17 Pro}"
# Accept a simulator name or a UDID.
if [[ "$SIM" =~ ^[0-9A-F-]{36}$ ]]; then DEST="platform=iOS Simulator,id=$SIM"; else DEST="platform=iOS Simulator,name=$SIM"; fi
(cd MemoriKit && swift test 2>&1 | grep -E "Test run|error:|✘") || exit 1
xcodegen -q
for attempt in 1 2; do
  scripts/seed-simulator.sh "$SIM" >/dev/null
  rm -rf /tmp/memori-backup-uitest .build/ui.xcresult
  xcrun simctl uninstall "$SIM" com.deploykat.memori 2>/dev/null
  xcodebuild -project Memori.xcodeproj -scheme Memori -destination "$DEST" \
    -derivedDataPath .build/dd -resultBundlePath .build/ui.xcresult test > .build/ui.log 2>&1
  echo "UI attempt $attempt:"
  grep -E "error:|Test Case.*(passed|failed)" .build/ui.log | sort -u
  if grep -q "TEST SUCCEEDED" .build/ui.log; then echo "ALL PASSED"; xcrun simctl shutdown all; exit 0; fi
done
xcrun simctl shutdown all
echo "UI tests FAILED (log: .build/ui.log, results: .build/ui.xcresult)"
exit 1
