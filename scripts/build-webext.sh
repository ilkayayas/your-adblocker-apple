#!/bin/bash
# Builds the Safari Web Extension's JavaScript into WebExtension/Resources
# (not committed). Run before building the app, and again after changing
# anything under WebExtension/js.
set -euo pipefail
cd "$(dirname "$0")/../WebExtension/js"
[ -d node_modules ] || npm ci --no-audit --no-fund
npm run --silent build
