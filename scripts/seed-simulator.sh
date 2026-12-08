#!/bin/bash
# Erase a simulator and fill it with a deterministic photo library for UI tests:
# 60 dated photos over 4 months, 3 exact duplicates, 3 near-duplicates, 3 similar shots, 3 recent photos, 1 recent video,
# and 1 public-domain portrait (Lincoln, Wikimedia Commons) so the "No People" scan has a person to exclude.
set -euo pipefail
SIM="${1:-iPhone 17 Pro}"
OUT="$(cd "$(dirname "$0")/.." && pwd)/.build/seed"
PICS=(/System/Library/Desktop\ Pictures/*.heic)

rm -rf "$OUT" && mkdir -p "$OUT"
jpg() { sips -s format jpeg -Z "$3" "$1" --out "$2" >/dev/null 2>&1; }
date_exif() { exiftool -q -overwrite_original "-DateTimeOriginal=$2" "-CreateDate=$2" "$1"; }

n=0
for m in 2025:07 2025:08 2025:09 2026:01; do
  for k in $(seq 1 15); do
    jpg "${PICS[$((n % 8))]}" "$OUT/p$n.jpg" 1600
    date_exif "$OUT/p$n.jpg" "$m:$(printf %02d $((k % 27 + 1))) 10:00:00"
    n=$((n + 1))
  done
done

jpg "${PICS[1]}" "$OUT/d.jpg" 1600
for k in 1 2 3; do cp "$OUT/d.jpg" "$OUT/dup$k.jpg"; date_exif "$OUT/dup$k.jpg" "2025:08:20 15:00:00"; done
jpg "${PICS[4]}" "$OUT/n.jpg" 1600
for k in 1 2 3; do
  sips -c $((1000 - k * 20)) $((1600 - k * 20)) "$OUT/n.jpg" --out "$OUT/near$k.jpg" >/dev/null 2>&1
  date_exif "$OUT/near$k.jpg" "2025:09:10 12:00:0$k"
done
# Similar: the same scene reframed a few times, 90 s apart (past the 60 s duplicate window).
jpg "${PICS[6]}" "$OUT/s.jpg" 1600
for k in 1 2 3; do
  sips -c $((1000 - k * 90)) $((1600 - k * 140)) "$OUT/s.jpg" --out "$OUT/similar$k.jpg" >/dev/null 2>&1
  date_exif "$OUT/similar$k.jpg" "2025:09:15 16:0$((k * 3 / 2)):$(( (k % 2) * 30 + 10 ))"
done
rm "$OUT/s.jpg"
# Low-quality shots for the Blurry category (Vision scores these around -0.4).
magick "$OUT/p0.jpg" -blur 0x18 "$OUT/blurred.jpg" && date_exif "$OUT/blurred.jpg" "2025:08:05 18:00:00"
magick "$OUT/near1.jpg" -brightness-contrast -70x-30 "$OUT/dark.jpg" && date_exif "$OUT/dark.jpg" "2025:08:06 22:00:00"
rm "$OUT/d.jpg" "$OUT/n.jpg"
for k in 1 2 3; do
  jpg "${PICS[$(((k + 5) % ${#PICS[@]}))]}" "$OUT/recent$k.jpg" 1200
  date_exif "$OUT/recent$k.jpg" "$(date -v-${k}d +%Y:%m:%d) 09:00:00"
done
ffmpeg -loglevel error -y -f lavfi -i testsrc=duration=6:size=720x1280:rate=30 -f lavfi -i sine=frequency=440:duration=6 \
  -c:v libx264 -pix_fmt yuv420p -c:a aac -shortest \
  -metadata creation_time="$(date -u -v-2d +%Y-%m-%dT%H:%M:%SZ)" "$OUT/clip.mp4"
# A second, larger and older video for the compress/trim tests.
ffmpeg -loglevel error -y -f lavfi -i mandelbrot=size=1080x1920:rate=30 -t 8 -f lavfi -i sine=frequency=330:duration=8 \
  -c:v libx264 -b:v 12M -pix_fmt yuv420p -c:a aac -shortest \
  -metadata creation_time="2025-03-01T10:00:00Z" "$OUT/clip2.mp4"

curl -sfL -A "MemoriTestSeed/1.0" -o "$OUT/person.jpg" \
  "https://upload.wikimedia.org/wikipedia/commons/a/ab/Abraham_Lincoln_O-77_matte_collodion_print.jpg" \
  && sips -Z 1600 "$OUT/person.jpg" >/dev/null && date_exif "$OUT/person.jpg" "2025:07:04 12:00:00" \
  || echo "warning: could not download the portrait; No People test will be skipped"

xcrun simctl shutdown "$SIM" 2>/dev/null || true
xcrun simctl erase "$SIM"
xcrun simctl boot "$SIM"
# simctl can't create albums: AlbumPickerTests launch with -debugSeedAlbum "Seed Album" and the app makes it.
xcrun simctl addmedia "$SIM" "$OUT"/*.jpg "$OUT/clip.mp4" "$OUT/clip2.mp4"
echo "Seeded $(ls "$OUT" | wc -l | tr -d ' ') items into $SIM"
