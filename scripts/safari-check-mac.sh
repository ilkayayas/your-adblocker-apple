#!/bin/bash
# The Safari comparison on this Mac: loads the local test pages in Safari with
# protection off, on, with the site allowed and with the trial ended, and
# compares what the pages report. Needs a Debug build of the Mac app and the
# seven Your Adblocker extensions switched on in Safari's settings (the web
# extension allowed on all websites).
#
# Safari on the Mac confirms a reload at once and goes on compiling large rule
# lists in the background, so the script waits after every change.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Build/Products/Debug/Your Adblocker.app"
OUT="build/safari-check-mac"
PORT=8765
SETTLE=15
HOST="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1)"
TEST_RULES="$HOST#?#.ext-target:contains(EXTENDED-CSS-AD)|||$HOST#\$#.css-inject-target { visibility: hidden !important; }|||$HOST#%#//scriptlet('set-constant', 'yourAdblockerScriptletTest', 'true')"

[ -d "$APP" ] || { echo "Build the Mac app first." >&2; exit 1; }
rm -rf "$OUT" && mkdir -p "$OUT"
rm -f Tests/site/reports.jsonl
python3 Tests/site/serve.py "$PORT" > "$OUT/server.log" 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT

configure() { # <label> <app arguments...>
    local label="$1"; shift
    pkill -f "Your Adblocker.app/Contents/MacOS" 2>/dev/null || true
    open -n -g "$APP" --stdout "$OUT/app-$label.log" --stderr "$OUT/app-$label.err" --args -skipSetup "$@" -printStatusAndExit
    for _ in $(seq 1 45); do
        sleep 4
        pgrep -f "Your Adblocker.app/Contents/MacOS" > /dev/null || break
    done
    sleep "$SETTLE"
}

load() { # <run label>
    for page in "?run=$1" "youtube.html?run=yt-$1"; do
        open -g -a Safari "http://$HOST:$PORT/$page"
        for _ in $(seq 1 30); do
            grep -q "\"run\": \"${page##*run=}\"" Tests/site/reports.jsonl 2>/dev/null && break
            sleep 1
        done
    done
    sleep 1
}

configure before -grantEntitlement lifetime -defaultCategories -testRules "$TEST_RULES" -testYouTubeHost "$HOST" -setProtection off -setAllowlist none
load before
configure after -setProtection on
load after
configure allowlisted -setAllowlist "$HOST"
load allowlisted
configure expired -setAllowlist none -grantEntitlement expired
load expired
configure restored -grantEntitlement lifetime

python3 - <<'PY'
import json, sys
reports, seen = {}, set()
for line in open("Tests/site/reports.jsonl"):
    report = json.loads(line)
    if not report.get("visible", True) or report["run"] in seen:
        continue
    seen.add(report["run"])
    reports.setdefault(report["run"].removeprefix("yt-"), {}).update({c["name"]: c["blocked"] for c in report["checks"]})
if "before" not in reports or "after" not in reports:
    sys.exit(f"The pages did not report both runs: {sorted(reports)}")
failures = 0
for name, after in reports["after"].items():
    before = reports["before"].get(name)
    expect_blocked = "stays" not in name
    if (expect_blocked and after and not before) or (not expect_blocked and not after):
        verdict = "works"
    elif expect_blocked and after and before:
        verdict = "inconclusive (blocked even with protection off)"
    else:
        verdict = "FAIL"
        failures += 1
    print(f"{verdict:48s} {name}")
for run, label in (("allowlisted", "allowed site"), ("expired", "trial ended")):
    different = [n for n, v in reports.get(run, {}).items() if v != reports["before"].get(n)]
    if run not in reports or different:
        failures += 1
        print(f"FAIL: {label}: {', '.join(different) or 'no report'}")
    else:
        print(f"works                                            {label}: nothing is blocked or hidden")
sys.exit(1 if failures else 0)
PY
