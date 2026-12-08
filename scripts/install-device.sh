#!/bin/sh
# Builds Memori and installs it on a connected iPhone (paid team: the development profile lasts about a year).
# Needs an Apple ID signed in to Xcode (Settings → Accounts) so it can make a provisioning profile.
# Usage: scripts/install-device.sh [coredevice id] [team id]
set -eu
cd "$(dirname "$0")/.."
DEVICE=${1:-$(xcrun devicectl list devices 2>/dev/null | grep -E 'available \(paired\)|connected' | grep -oE '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}' | head -1)}
TEAM=${2:-Y7PUQHHNJG}
[ -n "$DEVICE" ] || { echo "no paired iPhone found" >&2; exit 1; }
xcodegen -q
UDID=$(xcodebuild -project Memori.xcodeproj -scheme Memori -showdestinations 2>/dev/null | sed -n 's/.*platform:iOS, arch:arm64, id:\([^,]*\),.*/\1/p' | head -1)
[ -n "$UDID" ] || { echo "Xcode sees no iOS device destination" >&2; exit 1; }
mkdir -p build
xcodebuild -project Memori.xcodeproj -scheme Memori -configuration Release -destination "platform=iOS,id=$UDID" \
  -derivedDataPath build/device DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates build > build/device.log 2>&1 \
  || { grep -E "error:" build/device.log | sort -u >&2; echo "build failed (full log: build/device.log)" >&2; exit 1; }
APP=build/device/Build/Products/Release-iphoneos/Memori.app
xcrun devicectl device install app --device "$DEVICE" "$APP"
echo "installed on $DEVICE; profile expires $(security cms -D -i "$APP/embedded.mobileprovision" | plutil -extract ExpirationDate raw -o - -)"
