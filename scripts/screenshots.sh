#!/bin/bash
# Takes App Store screenshots in English and Turkish on the iPhone 6.9-inch and
# iPad 13-inch simulators: home, setup, purchase screen, DNS protection.
# Output: docs/screenshots/appstore/<device>/<language>/.
# Needs a Debug build for the simulator (the script builds it).
set -euo pipefail
cd "$(dirname "$0")/.."

APP_ID="$(grep -m1 '^APP_BUNDLE_ID' Config/Base.xcconfig | sed 's/.*= *//')"
APP="build/Build/Products/Debug-iphonesimulator/Your Adblocker.app"
OUT="docs/screenshots/appstore"
DEVICES=("iPhone 17 Pro Max" "iPad Pro 13-inch (M5)")

xcodebuild -project YourAdblocker.xcodeproj -scheme App -configuration Debug \
    -destination "platform=iOS Simulator,name=${DEVICES[0]}" -derivedDataPath build \
    -skipPackagePluginValidation build > build/screenshots-build.log 2>&1 \
    || { grep -E "error:" build/screenshots-build.log | head -5; exit 1; }

shot() { # <device> <language> <name> <seconds to wait> <launch arguments...>
    local device="$1" language="$2" name="$3" wait="$4"; shift 4
    xcrun simctl terminate "$device" "$APP_ID" 2>/dev/null || true
    xcrun simctl launch "$device" "$APP_ID" -AppleLanguages "($language)" -AppleLocale "${language}_TR" "$@" > /dev/null
    sleep "$wait"
    xcrun simctl io "$device" screenshot "$OUT/$folder/$language/$name.png" > /dev/null 2>&1
}

for device in "${DEVICES[@]}"; do
    folder="$(echo "$device" | tr ' ()' '---' | tr -s '-' | sed 's/-$//')"
    xcrun simctl bootstatus "$device" -b > /dev/null
    xcrun simctl install "$device" "$APP"
    xcrun simctl status_bar "$device" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 2>/dev/null || true
    # -screenshotMode makes the app show itself as it looks after setup (extensions
    # on, products loaded), so the simulators need no manual preparation.
    # Build the rules once so the header shows the rule count.
    xcrun simctl terminate "$device" "$APP_ID" 2>/dev/null || true
    xcrun simctl launch --console-pty "$device" "$APP_ID" -skipSetup -grantEntitlement lifetime -resetSettings -printStatusAndExit > /dev/null 2>&1 || true
    for language in en tr; do
        mkdir -p "$OUT/$folder/$language"
        shot "$device" "$language" 1-home 9 -skipSetup -screenshotMode -grantEntitlement lifetime
        shot "$device" "$language" 2-setup 7 -showSetup -screenshotMode -grantEntitlement lifetime
        shot "$device" "$language" 3-purchase 7 -skipSetup -showPaywall -screenshotMode -grantEntitlement none
        shot "$device" "$language" 4-dns 7 -skipSetup -showDNS -screenshotMode -grantEntitlement lifetime
    done
    # Leave the simulator with lifetime access again. The running app must be
    # stopped first: launching an app that is already running starts nothing and
    # the console would wait for it forever.
    xcrun simctl terminate "$device" "$APP_ID" 2>/dev/null || true
    xcrun simctl launch --console-pty "$device" "$APP_ID" -skipSetup -grantEntitlement lifetime -printStatusAndExit > /dev/null 2>&1 || true
    xcrun simctl status_bar "$device" clear 2>/dev/null || true
    echo "$device: $(ls "$OUT/$folder"/*/*.png | wc -l | tr -d ' ') screenshots"
done
