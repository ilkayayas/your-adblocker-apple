#!/bin/bash
# Downloads the filter lists that ship inside the app ("bundled snapshot") so that
# protection works on first launch and offline. Run before building a release.
# The snapshot is not committed; Snapshot/manifest.json records what was fetched.
set -euo pipefail

cd "$(dirname "$0")/.."
BASE="${FILTERS_BASE_URL:-https://raw.githubusercontent.com/AdguardTeam/FiltersRegistry/master/platforms}"
# Keep in sync with Core/FilterCatalog.swift.
IDS="2 11 3 25 4 18 19 20 21 22 256 1 6 7 8 9 13 16 23 26 27 224"

fetch_platform() { # <folder> <registry platform path>
    local folder="Snapshot/$1" path="$2" tmp
    tmp="$(mktemp -d)"
    for id in $IDS; do
        if curl -fsSL --retry 2 -o "$tmp/$id.txt" "$BASE/$path/filters/${id}_optimized.txt"; then
            grep -q '^! Title:' "$tmp/$id.txt" || { echo "filter $id ($1): unexpected content" >&2; exit 1; }
        else
            echo "filter $id is not published for $path; skipped" >&2
            rm -f "$tmp/$id.txt"
        fi
    done
    rm -rf "$folder" && mkdir -p "$(dirname "$folder")" && mv "$tmp" "$folder"
    echo "$1: $(ls "$folder" | wc -l | tr -d ' ') lists, $(du -sh "$folder" | cut -f1)"
}

fetch_platform ios ios
fetch_platform macos extension/safari

# The domain blocklist for DNS protection (same file on every platform).
curl -fsSL --retry 2 -o Snapshot/dns.txt "${DNS_FILTER_URL:-https://adguardteam.github.io/AdGuardSDNSFilter/Filters/filter.txt}"
grep -q '^! Title:' Snapshot/dns.txt || { echo "DNS filter: unexpected content" >&2; exit 1; }
echo "dns: $(grep -vc '^!' Snapshot/dns.txt) rules, $(du -h Snapshot/dns.txt | cut -f1)"

{
    echo "{"
    echo "  \"fetchedAt\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\","
    echo "  \"source\": \"$BASE\","
    echo "  \"lists\": {"
    first=1
    for platform in ios macos; do
        for file in Snapshot/$platform/*.txt; do
            id="$(basename "$file" .txt)"
            version="$(grep -m1 '^! Version:' "$file" | sed 's/^! Version: *//' | tr -d '\r')"
            [ $first -eq 1 ] || echo ","
            first=0
            printf '    "%s/%s": "%s"' "$platform" "$id" "$version"
        done
    done
    echo
    echo "  }"
    echo "}"
} > Snapshot/manifest.json
echo "wrote Snapshot/manifest.json"
