#!/bin/bash
# Generates the Xcode project. The packet tunnel target is included only when
# DNS_TUNNEL_ENABLED is YES in Config/Base.xcconfig (or Config/Local.xcconfig).
set -euo pipefail
cd "$(dirname "$0")/.."

# An environment variable overrides the files, for building the other variant:
#   DNS_TUNNEL_ENABLED=NO scripts/generate.sh   (and pass DNS_TUNNEL_ENABLED=NO to xcodebuild)
value="${DNS_TUNNEL_ENABLED:-}"
[ -n "$value" ] || value="$(cat Config/Base.xcconfig Config/Local.xcconfig 2>/dev/null | grep -E '^DNS_TUNNEL_ENABLED *=' | tail -1 | sed 's/.*= *//' | tr -d '[:space:]')"
if [ "$value" = "YES" ]; then
    export DNS_TUNNEL=true
else
    export DNS_TUNNEL=false
fi
echo "DNS tunnel: $value"
xcodegen generate
