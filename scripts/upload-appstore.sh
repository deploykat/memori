#!/bin/bash
# Archive a signed Release build and upload it to App Store Connect (TestFlight / review).
# Signs and uploads with an App Store Connect API key (no Apple ID in Xcode needed). The key file lives
# at ~/.appstoreconnect/private_keys/AuthKey_<id>.p8, never in the repo. ASC_KEY_ID / ASC_ISSUER_ID come from the
# environment or from ~/.appstoreconnect/memori.env.
#   ASC_KEY_ID=... ASC_ISSUER_ID=... scripts/upload-appstore.sh   → bumps the build number, archives, uploads
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f "$HOME/.appstoreconnect/memori.env" ] && . "$HOME/.appstoreconnect/memori.env"
KEY_ID=${ASC_KEY_ID:?set ASC_KEY_ID}
ISSUER=${ASC_ISSUER_ID:?set ASC_ISSUER_ID}
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_$KEY_ID.p8"
      -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER")
# Xcode's IPA step breaks with Homebrew's rsync 3.x ("Copy failed"): keep the system tools first.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH
OUT=build/appstore
# Every upload needs a new build number; use a timestamp so it always increases.
BUILD=$(date +%Y%m%d%H%M)
rm -rf "$OUT" && mkdir -p "$OUT"
xcodegen -q
cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST
xcodebuild -project Memori.xcodeproj -scheme Memori -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$OUT/Memori.xcarchive" \
  "${AUTH[@]}" CURRENT_PROJECT_VERSION="$BUILD" archive -quiet
xcodebuild -exportArchive -archivePath "$OUT/Memori.xcarchive" -exportPath "$OUT" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" "${AUTH[@]}"
echo "Uploaded build $BUILD. It shows up in App Store Connect › TestFlight after processing (~10–30 min)."
