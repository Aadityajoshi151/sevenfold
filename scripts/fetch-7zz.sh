#!/usr/bin/env bash
# Downloads the official 7-Zip console builds for macOS and combines the
# Apple Silicon and Intel versions into one universal 7zz in Vendor/,
# where the app build and the tests pick it up.
#
# Usage:  scripts/fetch-7zz.sh
# Bump:   change SEVENZIP_TAG (e.g. 26.06) and the two checksums below.
set -euo pipefail

SEVENZIP_TAG="${SEVENZIP_TAG:-26.06}"
# Pin these after the first download you have verified. Empty = print the hash and continue.
SHA256_ARM64="${SHA256_ARM64:-}"
SHA256_X64="${SHA256_X64:-}"

NODOT="${SEVENZIP_TAG//./}"   # 26.06 -> 2606
BASE="https://github.com/ip7z/7zip/releases/download/${SEVENZIP_TAG}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/Vendor"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# fetch <arch-label> <file-name> <expected-sha256>
fetch() {
    local label="$1" file="$2" expected="$3"
    echo "Downloading $BASE/$file"
    curl -fL --retry 3 -o "$tmp/$file" "$BASE/$file"

    local actual
    actual="$(shasum -a 256 "$tmp/$file" | awk '{print $1}')"
    if [[ -n "$expected" ]]; then
        if [[ "$actual" != "$expected" ]]; then
            echo "error: checksum mismatch for $file" >&2
            echo "  expected $expected" >&2
            echo "  got      $actual" >&2
            exit 1
        fi
        echo "Checksum OK ($label)"
    else
        echo "warning: no pinned checksum for $label. SHA-256: $actual"
    fi

    mkdir -p "$tmp/$label"
    tar -xf "$tmp/$file" -C "$tmp/$label"
}

fetch arm64 "7z${NODOT}-mac.tar.xz" "$SHA256_ARM64"
fetch x64   "7z${NODOT}-mac-x64.tar.xz" "$SHA256_X64"

mkdir -p "$VENDOR"
lipo -create "$tmp/arm64/7zz" "$tmp/x64/7zz" -output "$VENDOR/7zz"
chmod 755 "$VENDOR/7zz"
cp "$tmp/arm64/License.txt" "$VENDOR/7-Zip-License.txt"
echo "$SEVENZIP_TAG" > "$VENDOR/VERSION"

echo
"$VENDOR/7zz" | grep -m1 '^7-Zip' || true
echo "Architectures: $(lipo -archs "$VENDOR/7zz")"
echo "Installed to $VENDOR/7zz"
