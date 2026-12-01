#!/bin/bash
# The licence notice and the source link belong to Settings → About in the app
# and to nothing else. This checks the places the UI test cannot reach: the
# Safari extension's popup and its strings. Exits 1 when something is found.
set -euo pipefail
cd "$(dirname "$0")/.."
pattern='gpl|general public licen[sc]e|source code|open[- ]source|kaynak kod|açık kaynak'
if grep -rniE "$pattern" WebExtension/js/src/popup WebExtension/js/static/_locales WebExtension/js/static/manifest.json; then
    echo "The Safari extension's popup or strings mention the licence or the source code." >&2
    exit 1
fi
echo "Safari extension popup and strings: no licence or source mention."
