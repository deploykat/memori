#!/bin/bash
# Run the perf walkthrough against whatever library the simulator has (see seed-large.sh)
# and print a summary of the "perf" timings the app logged.
#   scripts/perf.sh [simulator=iPhone 17 Pro]
set -uo pipefail
cd "$(dirname "$0")/.."
SIM="${1:-iPhone 17 Pro}"
# Accept a simulator name or a UDID.
if [[ "$SIM" =~ ^[0-9A-F-]{36}$ ]]; then DEST="platform=iOS Simulator,id=$SIM"; else DEST="platform=iOS Simulator,name=$SIM"; fi
xcodegen -q
since=$(date "+%Y-%m-%d %H:%M:%S")
TEST_RUNNER_MEMORI_PERF=1 xcodebuild -project Memori.xcodeproj -scheme Memori -destination "$DEST" \
  -derivedDataPath .build/dd -resultBundlePath .build/perf-$(date +%s).xcresult test \
  -only-testing:MemoriUITests/PerfProbeTests > .build/perf.log 2>&1
grep -E "Test Case.*(passed|failed|skipped)" .build/perf.log
xcrun simctl spawn "$SIM" log show --start "$since" --info --predicate 'subsystem == "com.deploykat.memori" AND category == "perf"' 2>/dev/null \
  | grep -oE 'perf [^ ]+( [0-9.]+ms)?' | awk '
    NF==3 { gsub("ms","",$3); n[$2]++; s[$2]+=$3; if ($3>m[$2]) m[$2]=$3; next }
    NF==2 { c[$2]++ }
    END {
      printf "%-34s %6s %10s %10s\n", "probe", "count", "avg ms", "max ms"
      for (k in n) printf "%-34s %6d %10.1f %10.1f\n", k, n[k], s[k]/n[k], m[k]
      for (k in c) printf "%-34s %6d\n", k, c[k]
    }' | sort
