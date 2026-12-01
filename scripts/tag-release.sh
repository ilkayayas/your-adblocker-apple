#!/bin/bash
# Tags the commit that an App Store release was built from, so that the
# published source always matches the shipped build.
# Usage: scripts/tag-release.sh 1.0.0
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:?version required, for example 1.0.0}"
configured="$(grep -m1 '^MARKETING_VERSION' Config/Base.xcconfig | sed 's/.*= *//' | tr -d '[:space:]')"
if [ "$version" != "$configured" ]; then
    echo "MARKETING_VERSION in Config/Base.xcconfig is $configured, not $version." >&2
    exit 1
fi
if [ -n "$(git status --porcelain)" ]; then
    echo "The working tree has uncommitted changes; commit them first." >&2
    exit 1
fi
if git rev-parse "v$version" > /dev/null 2>&1; then
    echo "Tag v$version already exists." >&2
    exit 1
fi
git tag -a "v$version" -m "Release $version"
echo "Tagged v$version at $(git rev-parse --short HEAD). Push it with: git push origin v$version"
