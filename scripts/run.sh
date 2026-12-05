#!/usr/bin/env bash
# Builds a Debug copy of Sevenfold and launches it.
# Usage: scripts/run.sh [archive-to-open]
set -euo pipefail
cd "$(dirname "$0")/.."

command -v xcodegen >/dev/null || { echo "error: install XcodeGen first: brew install xcodegen" >&2; exit 1; }
[[ -x Vendor/7zz ]] || scripts/fetch-7zz.sh

xcodegen --quiet
xcodebuild \
    -project Sevenfold.xcodeproj \
    -scheme Sevenfold \
    -configuration Debug \
    -derivedDataPath build \
    -quiet \
    build

APP="build/Build/Products/Debug/Sevenfold.app"
echo "Built $APP"
if [[ $# -gt 0 ]]; then
    open -a "$PWD/$APP" "$@"
else
    open "$APP"
fi
