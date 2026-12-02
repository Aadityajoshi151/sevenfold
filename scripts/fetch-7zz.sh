#!/usr/bin/env bash
# Downloads the official 7-Zip console build for macOS (universal arm64 + x86_64)
# into Vendor/, where the app build and the tests pick it up.
#
# Usage:  scripts/fetch-7zz.sh
# Bump:   change SEVENZIP_VERSION (e.g. 2606 = 26.06) and SEVENZIP_SHA256 below.
set -euo pipefail

SEVENZIP_VERSION="${SEVENZIP_VERSION:-2606}"
# Pin this after the first download you have verified. Empty = print the hash and continue.
SEVENZIP_SHA256="${SEVENZIP_SHA256:-}"

URL="https://www.7-zip.org/a/7z${SEVENZIP_VERSION}-mac.tar.xz"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/Vendor"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "Downloading $URL"
curl -fL --retry 3 -o "$tmp/7z.tar.xz" "$URL"

actual="$(shasum -a 256 "$tmp/7z.tar.xz" | awk '{print $1}')"
if [[ -n "$SEVENZIP_SHA256" ]]; then
    if [[ "$actual" != "$SEVENZIP_SHA256" ]]; then
        echo "error: checksum mismatch" >&2
        echo "  expected $SEVENZIP_SHA256" >&2
        echo "  got      $actual" >&2
        exit 1
    fi
    echo "Checksum OK"
else
    echo "warning: no pinned checksum. SHA-256 of this download:"
    echo "  $actual"
    echo "  Compare it with the release, then set SEVENZIP_SHA256 in this script."
fi

mkdir -p "$tmp/x" "$VENDOR"
tar -xf "$tmp/7z.tar.xz" -C "$tmp/x"

install -m 755 "$tmp/x/7zz" "$VENDOR/7zz"
cp "$tmp/x/License.txt" "$VENDOR/7-Zip-License.txt"
echo "$SEVENZIP_VERSION" > "$VENDOR/VERSION"

echo
"$VENDOR/7zz" | grep -m1 '^7-Zip'
lipo -archs "$VENDOR/7zz" 2>/dev/null | sed 's/^/Architectures: /' || true
echo "Installed to $VENDOR/7zz"
