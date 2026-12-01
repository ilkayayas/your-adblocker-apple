#!/bin/bash
# Archives the Release build for iOS and macOS and uploads both to App Store
# Connect. Needs: the app record in App Store Connect, an Apple ID signed in to
# Xcode with access to the team, and DEVELOPMENT_TEAM in Config/Local.xcconfig.
# Raise CURRENT_PROJECT_VERSION in Config/Base.xcconfig before every upload.
#
# Usage: scripts/upload-build.sh [ios|macos|both] [export|upload]   (default: both upload)
set -euo pipefail
cd "$(dirname "$0")/.."

WHAT="${1:-both}"
DESTINATION="${2:-upload}"
TEAM="$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' Config/Local.xcconfig | head -1)"
[ -n "$TEAM" ] || { echo "Set DEVELOPMENT_TEAM in Config/Local.xcconfig" >&2; exit 1; }

./scripts/generate.sh > /dev/null
mkdir -p build/archives
OPTIONS="build/archives/export-options.plist"
cat > "$OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$DESTINATION</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$TEAM</string>
</dict></plist>
PLIST

ship() { # <iOS|macOS>
    local platform="$1" archive="build/archives/YourAdblocker-$1.xcarchive" log="build/archives/$1.log"
    echo "== $platform: archive"
    xcodebuild -project YourAdblocker.xcodeproj -scheme App -configuration Release \
        -destination "generic/platform=$platform" -derivedDataPath build -skipPackagePluginValidation \
        -allowProvisioningUpdates -archivePath "$archive" archive > "$log" 2>&1 \
        || { grep -E "error:" "$log" | sort -u | head -8; exit 1; }
    echo "== $platform: $DESTINATION"
    rm -rf "build/export-$platform"
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "build/export-$platform" \
        -exportOptionsPlist "$OPTIONS" -allowProvisioningUpdates >> "$log" 2>&1 \
        || { grep -E "error" "$log" | sort -u | tail -8; exit 1; }
    grep -E "\*\* EXPORT|Upload succeeded|Uploaded" "$log" | tail -2
}

case "$WHAT" in
    ios) ship iOS ;;
    macos) ship macOS ;;
    both) ship iOS; ship macOS ;;
    *) echo "ios, macos or both" >&2; exit 1 ;;
esac
