#!/bin/bash
# Build an unsigned Memori.ipa for AltStore / SideStore (they re-sign it with your Apple ID).
#   scripts/export-ipa.sh            → build/Memori.ipa
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build
rm -rf "$OUT/Memori.xcarchive" "$OUT/Payload" "$OUT/Memori.ipa"
mkdir -p "$OUT"
xcodegen -q
xcodebuild -project Memori.xcodeproj -scheme Memori -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$OUT/Memori.xcarchive" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  archive -quiet
mkdir -p "$OUT/Payload"
cp -R "$OUT/Memori.xcarchive/Products/Applications/Memori.app" "$OUT/Payload/"
(cd "$OUT" && zip -qry Memori.ipa Payload)
rm -rf "$OUT/Payload"
echo "Built $OUT/Memori.ipa ($(du -h "$OUT/Memori.ipa" | cut -f1))"
echo "Note: AltStore appends its own suffix to the bundle ID, so this is a separate install from the"
echo "Xcode one — move your progress with Settings › Backup › Restore."
