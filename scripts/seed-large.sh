#!/bin/bash
# Erase a simulator and fill it with N small photos spread over 6 years, for performance measurements.
#   scripts/seed-large.sh [count=10000] [simulator=iPhone 17 Pro]
set -euo pipefail
COUNT="${1:-10000}"
SIM="${2:-iPhone 17 Pro}"
OUT="$(cd "$(dirname "$0")/.." && pwd)/.build/seed-large"
PICS=(/System/Library/Desktop\ Pictures/*.heic)

rm -rf "$OUT" && mkdir -p "$OUT/base" "$OUT/photos"
for i in "${!PICS[@]}"; do sips -s format jpeg -Z 600 "${PICS[$i]}" --out "$OUT/base/b$i.jpg" >/dev/null 2>&1; done
start=$(date -j -f "%Y-%m-%d" "2020-01-01" +%s)
span=$((6 * 365 * 86400))
for n in $(seq 1 "$COUNT"); do
  ts=$((start + (RANDOM * 32768 + RANDOM) % span))
  name=$(date -r "$ts" +%Y%m%d_%H%M%S)_$n.jpg
  cp "$OUT/base/b$((n % ${#PICS[@]})).jpg" "$OUT/photos/$name"
done
# exiftool reads the date back out of each filename in one pass.
exiftool -q -overwrite_original "-DateTimeOriginal<Filename" "-CreateDate<Filename" "$OUT/photos"

xcrun simctl shutdown "$SIM" 2>/dev/null || true
xcrun simctl erase "$SIM"
xcrun simctl boot "$SIM"
find "$OUT/photos" -name "*.jpg" -print0 | xargs -0 -n 1000 xcrun simctl addmedia "$SIM"
echo "Seeded $COUNT photos into $SIM"
