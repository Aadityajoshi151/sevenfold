#!/usr/bin/env bash
# Builds a universal Release copy of Sevenfold and packs it into a .dmg.
# Usage: scripts/make-dmg.sh [version]     (default: latest git tag)
# Output: dist/Sevenfold-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.0.0}"

command -v xcodegen >/dev/null || { echo "error: brew install xcodegen" >&2; exit 1; }
[[ -x Vendor/7zz ]] || scripts/fetch-7zz.sh

xcodegen --quiet
xcodebuild \
    -project Sevenfold.xcodeproj \
    -scheme Sevenfold \
    -configuration Release \
    -derivedDataPath build \
    ARCHS="arm64 x86_64" \
    ONLY_ACTIVE_ARCH=NO \
    MARKETING_VERSION="$VERSION" \
    -quiet \
    build

APP="build/Build/Products/Release/Sevenfold.app"
codesign --verify --deep --strict "$APP"
echo "App architectures: $(lipo -archs "$APP/Contents/MacOS/Sevenfold")"
echo "7zz architectures: $(lipo -archs "$APP/Contents/MacOS/7zz")"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

mkdir -p dist
DMG="dist/Sevenfold-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Sevenfold $VERSION" -srcfolder "$STAGE" -format UDZO -quiet "$DMG"

echo "Created $DMG"
shasum -a 256 "$DMG"
