#!/bin/bash
# Proves that DNS_TUNNEL_ENABLED really removes Local filtering from the app:
# builds both variants for iOS devices and inspects the products.
#   NO : no tunnel extension, no DnsLibs framework, no packet-tunnel entitlement,
#        no tunnel code in the app binary; DNS settings (Native mode) remain.
#   YES: all of them present.
# Leaves the project generated according to Config/Base.xcconfig.
set -euo pipefail
cd "$(dirname "$0")/.."

failures=0
check() { # <description> <expected: yes|no> <command...>
    local description="$1" expected="$2"; shift 2
    local actual=no
    if "$@" > /dev/null 2>&1; then actual=yes; fi
    if [ "$actual" = "$expected" ]; then
        echo "  ok    $description: $actual"
    else
        echo "  FAIL  $description: $actual (expected $expected)"
        failures=$((failures + 1))
    fi
}

inspect() { # <YES|NO>
    local flag="$1" expected=no
    [ "$flag" = YES ] && expected=yes
    local out="build-flag-$flag"
    echo "== DNS_TUNNEL_ENABLED=$flag"
    DNS_TUNNEL_ENABLED="$flag" scripts/generate.sh > /dev/null
    xcodebuild -project YourAdblocker.xcodeproj -scheme App -configuration Release \
        -destination 'generic/platform=iOS' -derivedDataPath "$out" \
        -skipPackagePluginValidation -allowProvisioningUpdates DNS_TUNNEL_ENABLED="$flag" build \
        > "$out.log" 2>&1 || { grep -E "error:" "$out.log" | head -5; echo "  FAIL  build"; failures=$((failures + 1)); return; }
    local app="$out/Build/Products/Release-iphoneos/Your Adblocker.app"
    local entitlements; entitlements="$(codesign -d --entitlements - "$app" 2>/dev/null)"
    check "tunnel extension embedded" "$expected" test -d "$app/PlugIns/Tunnel.appex"
    check "DnsLibs framework embedded" "$expected" test -d "$app/Frameworks/AGDnsProxy.framework"
    check "packet-tunnel-provider entitlement" "$expected" grep -q "packet-tunnel-provider" <<< "$entitlements"
    check "tunnel code in the app binary" "$expected" bash -c "strings '$app/Your Adblocker' | grep -q 'NETunnelProviderManager\|\.Tunnel$'"
    check "dns-settings entitlement (Native mode)" yes grep -q "dns-settings" <<< "$entitlements"
    check "six content blockers and the web extension" yes bash -c "[ \$(ls '$app/PlugIns' | grep -c -E 'Blocker|WebExtension') -eq 7 ]"
}

inspect NO
inspect YES
scripts/generate.sh > /dev/null
[ "$failures" -eq 0 ] && echo "Both variants are as expected." || { echo "$failures check(s) failed."; exit 1; }
