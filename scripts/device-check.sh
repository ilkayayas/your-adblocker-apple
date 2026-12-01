#!/bin/bash
# Checks on a connected, unlocked iPhone or iPad that the simulator cannot do:
# the background refresh steps and their timing, whether iOS accepted the
# background request, and that DNS filtering keeps answering while the allowed
# sites change. Leaves DNS protection off and the allowed sites empty.
#
# Usage: scripts/device-check.sh <device identifier from `xcrun devicectl list devices`>
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE="${1:?device identifier required}"
APP_ID="$(grep -m1 '^APP_BUNDLE_ID' Config/Base.xcconfig | sed 's/.*= *//')"
OUT="build/device-check"
rm -rf "$OUT" && mkdir -p "$OUT"

xcodebuild -project YourAdblocker.xcodeproj -scheme App -configuration Debug -destination "platform=iOS,id=$DEVICE" \
    -derivedDataPath build -skipPackagePluginValidation -allowProvisioningUpdates build > "$OUT/build.log" 2>&1 \
    || { grep -E "error:" "$OUT/build.log" | head -5; exit 1; }
xcrun devicectl device install app --device "$DEVICE" "build/Build/Products/Debug-iphoneos/Your Adblocker.app" > "$OUT/install.log" 2>&1 \
    || { grep -iE "error|locked" "$OUT/install.log" | head -3; exit 1; }

app() { # <label> <app arguments...>
    local label="$1"; shift
    xcrun devicectl device process launch --console --terminate-existing --device "$DEVICE" "$APP_ID" -- \
        -skipSetup "$@" -printStatusAndExit > "$OUT/$label.log" 2>&1 || true
}

echo "== Background refresh =="
app background -grantEntitlement lifetime -setProtection on -setAllowlist none -backgroundSteps
grep -E "BACKGROUND-STEP|BACKGROUND-REQUEST|LAST-ERROR" "$OUT/background.log" || echo "FAIL: no output (is the device unlocked?)"

echo "== DNS filtering across changes of the allowed sites =="
failures=0
probe() { # <label> <expect blocked: yes|no> <ad host> <neutral host> <app arguments...>
    local label="$1" expect="$2" ad="$3" neutral="$4"; shift 4
    app "$label" "$@" -dnsProbe -probeHosts "$ad,$neutral"
    local adLine neutralLine
    adLine="$(grep "DNS-PROBE $ad" "$OUT/$label.log" || true)"
    neutralLine="$(grep "DNS-PROBE $neutral" "$OUT/$label.log" || true)"
    local blocked=no
    [[ "$adLine" == *"no address"* ]] && blocked=yes
    local verdict=works
    if [ -z "$adLine" ] || [ "$blocked" != "$expect" ] || [ -z "$neutralLine" ] || [[ "$neutralLine" == *"no address"* ]]; then
        verdict=FAIL; failures=$((failures + 1))
    fi
    printf "%-6s %-28s %s | %s\n" "$verdict" "$label" "${adLine:-no answer line}" "${neutralLine:-no answer line}"
}
probe "tunnel-on"      yes stats.g.doubleclick.net       example.org   -setAllowlist none -setDNS local
probe "site-allowed"   no  ad.doubleclick.net            apple.com     -setAllowlist doubleclick.net
probe "allowed-removed" yes pubads.g.doubleclick.net     wikipedia.org -setAllowlist none
probe "allowed-again"  no  securepubads.g.doubleclick.net github.com   -setAllowlist doubleclick.net
app dns-off -setAllowlist none -setDNS off
grep -E "DNS-TUNNEL" "$OUT/allowed-again.log" | cut -c1-120 || true
exit $((failures > 0))
