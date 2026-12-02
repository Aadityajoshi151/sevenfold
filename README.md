# Sevenfold

A native macOS app for 7-Zip: browse, extract and create archives with a
modern Mac interface and Finder integration. It uses the official `7zz`
console program from [7-zip.org](https://www.7-zip.org) as its engine.

> Status: early development. The engine layer (SevenZipKit) is in place;
> the app UI is next.

## Planned features

- Browse archives (7z, zip, rar, tar, gz, xz, bz2, iso and everything else 7-Zip reads)
- Extract everything or only selected files, drag files out to Finder
- Create 7z / zip / tar / gz / bz2 / xz archives: compression level, AES-256
  password, encrypted file names (7z), split volumes
- Test, add to and delete from existing archives
- Finder: double-click to open, right-click Quick Actions
  (Compress, Extract Here, Extract to Folder, Test)

## Requirements

- macOS 14 Sonoma or later (Apple Silicon or Intel)
- To build: Xcode 15 or later

## Repository layout

```
Packages/SevenZipKit/   Swift package wrapping 7zz (list, extract, test, create, add, delete)
scripts/fetch-7zz.sh    downloads the official 7zz into Vendor/
App/                    the SwiftUI app (coming in milestone 2)
```

## Developing

Get a `7zz` engine, either from Homebrew:

```sh
brew install sevenzip
```

or the official build, downloaded into `Vendor/`:

```sh
scripts/fetch-7zz.sh
export SEVENFOLD_7ZZ="$PWD/Vendor/7zz"
```

Run the engine tests:

```sh
cd Packages/SevenZipKit
swift test
```

Tests that need a real `7zz` are skipped automatically if it can't be found.

## Licence

Sevenfold is free software under the [GNU GPL v3](LICENSE).
It bundles 7-Zip, which has its own licence. See [THIRD_PARTY.md](THIRD_PARTY.md).
