#!/bin/bash
# Loads the local test page in the simulator's Safari twice, with protection off
# and on, and compares what the page reports. Needs the app built for the
# simulator and our Safari extensions enabled there (run the UI test
# AppUITests/EnableBlockersTests in the UITests scheme once).
#
# Usage: scripts/safari-check.sh [simulator name]   (default: iPhone 17 Pro)
# Screenshots land in build/safari-check/.
set -euo pipefail
cd "$(dirname "$0")/.."

SIM_NAME="${1:-iPhone 17 Pro}"
APP_ID="$(grep -m1 '^APP_BUNDLE_ID' Config/Base.xcconfig | sed 's/.*= *//')"
APP="build/Build/Products/Debug-iphonesimulator/Your Adblocker.app"
OUT="build/safari-check"
PORT=8765
# The page is opened through the LAN address: AdGuard Base exempts "localhost".
HOST="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1)"

# Rules only the web extension can apply, for the test page's host.
TEST_RULES="$HOST#?#.ext-target:contains(EXTENDED-CSS-AD)|||$HOST#\$#.css-inject-target { visibility: hidden !important; }|||$HOST#%#//scriptlet('set-constant', 'yourAdblockerScriptletTest', 'true')"

[ -d "$APP" ] || { echo "Build the app for the simulator first." >&2; exit 1; }
rm -rf "$OUT" && mkdir -p "$OUT"
rm -f Tests/site/reports.jsonl
python3 Tests/site/serve.py "$PORT" > "$OUT/server.log" 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT

xcrun simctl bootstatus "$SIM_NAME" -b > /dev/null
xcrun simctl install "$SIM_NAME" "$APP"

open_page() { # <url> <run label>
    xcrun simctl openurl "$SIM_NAME" "$1"
    for _ in $(seq 1 30); do
        grep -q "\"run\": \"$2\"" Tests/site/reports.jsonl 2>/dev/null && break
        sleep 1
    done
    sleep 1
}

run() { # <on|off> <label> <allowlist: comma-separated hosts or "none"> [entitlement: lifetime|trial|expired|none]
    xcrun simctl terminate "$SIM_NAME" "$APP_ID" 2>/dev/null || true
    xcrun simctl launch --console-pty "$SIM_NAME" "$APP_ID" -skipSetup -grantEntitlement "${4:-lifetime}" -defaultCategories -testRules "$TEST_RULES" -testYouTubeHost "$HOST" -setProtection "$1" -setAllowlist "$3" -printStatusAndExit > "$OUT/app-$2.log" 2>&1 || true
    xcrun simctl terminate "$SIM_NAME" com.apple.mobilesafari 2>/dev/null || true
    open_page "http://$HOST:$PORT/?run=$2" "$2"
    xcrun simctl io "$SIM_NAME" screenshot "$OUT/$2.png" > /dev/null 2>&1
    open_page "http://$HOST:$PORT/youtube.html?run=yt-$2" "yt-$2"
    xcrun simctl io "$SIM_NAME" screenshot "$OUT/yt-$2.png" > /dev/null 2>&1
}

run off before none
run on after none
run on allowlisted "$HOST"
# Protection switched on, but the free trial is over: nothing may be blocked.
run on expired none expired
run on restored none > /dev/null 2>&1 || true

# The popup: allow the test site, load the page, block it again, load the page.
TEST_RUNNER_CHECK_URL="http://$HOST:$PORT/?run=x" xcodebuild -project YourAdblocker.xcodeproj -scheme UITests \
    -configuration Debug -destination "platform=iOS Simulator,name=$SIM_NAME" -derivedDataPath build \
    -skipPackagePluginValidation test -only-testing:AppUITests/SafariPageTests/testPopupAllowsAndBlocksTheSite \
    -resultBundlePath "$OUT/popup.xcresult" > "$OUT/popup.log" 2>&1 \
    || grep -E " error: " "$OUT/popup.log" | cut -c1-300 | head -5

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
if "before" not in reports or "after" not in reports:
    sys.exit("The page did not report both runs.")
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
# On an allowed site nothing of ours may act: every check must look like "before".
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
    # The popup test only loads the main page, not the fake player.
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
