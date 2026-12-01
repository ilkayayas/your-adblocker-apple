#!/bin/bash
# Same comparison as scripts/safari-check.sh, on a connected iPhone or iPad.
# Everything is driven by UI tests: they switch the six content blockers on in
# Settings and open the page in Safari itself (the default browser may be another
# one). The device must be unlocked and on the same network as this Mac.
#
# Usage: scripts/safari-check-device.sh <device identifier from `xcrun devicectl list devices`>
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE="${1:?device identifier required}"
APP_ID="$(grep -m1 '^APP_BUNDLE_ID' Config/Base.xcconfig | sed 's/.*= *//')"
OUT="build/safari-check-device"
PORT=8765
HOST="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1)"
COMMON=(-project YourAdblocker.xcodeproj -configuration Debug -destination "platform=iOS,id=$DEVICE"
    -derivedDataPath build -skipPackagePluginValidation -allowProvisioningUpdates)
BUILD_APP=(xcodebuild -scheme App "${COMMON[@]}")
# The UITests scheme does not contain the app, so a test session never reinstalls it.
XCODEBUILD=(xcodebuild -scheme UITests "${COMMON[@]}")

rm -rf "$OUT" && mkdir -p "$OUT"
rm -f Tests/site/reports.jsonl
python3 Tests/site/serve.py "$PORT" > "$OUT/server.log" 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT

# Install the app first; the test session itself never touches it.
# Rules only the web extension can apply, for the test page's host.
TEST_RULES="$HOST#?#.ext-target:contains(EXTENDED-CSS-AD)|||$HOST#\$#.css-inject-target { visibility: hidden !important; }|||$HOST#%#//scriptlet('set-constant', 'yourAdblockerScriptletTest', 'true')"

"${BUILD_APP[@]}" build > "$OUT/build.log" 2>&1 || { grep -E " error: " "$OUT/build.log" | head; exit 1; }
xcrun devicectl device install app --device "$DEVICE" "build/Build/Products/Debug-iphoneos/Your Adblocker.app" > /dev/null

"${XCODEBUILD[@]}" build-for-testing > "$OUT/build-tests.log" 2>&1 || { grep -E " error: " "$OUT/build-tests.log" | head; exit 1; }

# Make sure Safari is running; the page test brings it forward without quitting it.
xcrun devicectl device process launch --device "$DEVICE" com.apple.mobilesafari > /dev/null 2>&1 || true

# Switch the six content blockers on in Settings.
"${XCODEBUILD[@]}" test-without-building -only-testing:AppUITests/EnableBlockersTests > "$OUT/enable.log" 2>&1 \
    || { grep -E " error: " "$OUT/enable.log" | cut -c1-400 | head -5; exit 1; }

run() { # <on|off> <label> <allowlist: comma-separated hosts or "none"> [entitlement: lifetime|trial|expired|none]
    # The app applies the state, rebuilds the rules, reloads the blockers and exits.
    xcrun devicectl device process launch --console --terminate-existing --device "$DEVICE" "$APP_ID" -- \
        -skipSetup -grantEntitlement "${4:-lifetime}" -defaultCategories -testRules "$TEST_RULES" -testYouTubeHost "$HOST" -setProtection "$1" -setAllowlist "$3" -printStatusAndExit > "$OUT/app-$2.log" 2>&1 || true
    echo "$2: $(grep -c 'BLOCKER-ENABLED .* true' "$OUT/app-$2.log") content blockers enabled"
    [ "$2" = restored ] && return
    TEST_RUNNER_CHECK_URL="http://$HOST:$PORT/?run=$2 http://$HOST:$PORT/youtube.html?run=yt-$2" "${XCODEBUILD[@]}" test-without-building \
        -only-testing:AppUITests/SafariPageTests/testOpenTestPageInSafari -resultBundlePath "$OUT/$2.xcresult" > "$OUT/test-$2.log" 2>&1 \
        || grep -E " error: " "$OUT/test-$2.log" | cut -c1-400 | head -5
}

run off before none
run on after none
run on allowlisted "$HOST"
# Protection switched on, but the free trial is over: nothing may be blocked.
run on expired none expired
run on restored none

# The popup: allow the test site, load the page, block it again, load the page.
TEST_RUNNER_CHECK_URL="http://$HOST:$PORT/?run=x" "${XCODEBUILD[@]}" test-without-building \
    -only-testing:AppUITests/SafariPageTests/testPopupAllowsAndBlocksTheSite -resultBundlePath "$OUT/popup.xcresult" > "$OUT/popup.log" 2>&1 \
    || grep -E " error: " "$OUT/popup.log" | cut -c1-400 | head -5

python3 - <<'PY'
import json, sys
reports = {}
seen = set()
for line in open("Tests/site/reports.jsonl"):
    report = json.loads(line)
    # Safari preloads a page while its address is typed; that hidden load runs
    # without extensions. Only loads the user could see count.
    if not report.get("visible", True):
        continue
    # A tab that reloads itself (after the popup changed something) reports
    # again under the same label; the first load is the one that was asked for.
    if report["run"] in seen:
        continue
    seen.add(report["run"])
    # The fake player page reports as "yt-<run>"; fold it into the same run.
    run = report["run"].removeprefix("yt-")
    reports.setdefault(run, {}).update({c["name"]: c["blocked"] for c in report["checks"]})
    agent = report["userAgent"]
print(agent)
if "before" not in reports or "after" not in reports:
    sys.exit(f"The page did not report both runs: {list(reports)}")
failures = 0
for name, after in reports["after"].items():
    before = reports["before"].get(name)
    expect_blocked = "stays" not in name
    if expect_blocked and after and not before:
        verdict = "works"
    elif expect_blocked and after and before:
        verdict = "inconclusive (blocked even with protection off)"
    elif expect_blocked:
        verdict = "FAIL (not blocked)"
        failures += 1
    elif after:
        verdict = "FAIL (must not be blocked)"
        failures += 1
    else:
        verdict = "works"
    print(f"{verdict:48s} {name}")
if "allowlisted" in reports:
    different = [n for n, v in reports["allowlisted"].items() if v != reports["before"].get(n)]
    if different:
        failures += 1
        print("FAIL: allowed site still affected:", ", ".join(different))
    else:
        print("works                                            allowed site: nothing is blocked or hidden")
if "expired" in reports:
    different = [n for n, v in reports["expired"].items() if v != reports["before"].get(n)]
    if different:
        failures += 1
        print("FAIL: trial ended but still active:", ", ".join(different))
    else:
        print("works                                            trial ended: nothing is blocked or hidden")
# The popup must have the same effect as the app's settings.
def same(run, reference, what):
    global failures
    if run not in reports:
        failures += 1
        print(f"FAIL: no report for the popup step '{run}'")
        return
    different = [n for n, v in reports[run].items() if v != reports[reference].get(n)]
    if different:
        failures += 1
        print(f"FAIL: popup, {what}: differs from '{reference}':", ", ".join(different))
    else:
        print(f"works                                            popup: {what}")
same("popup-allowed", "before", "allowing the site stops all blocking")
same("popup-blocked", "after", "blocking the site again restores it")
sys.exit(1 if failures else 0)
PY
