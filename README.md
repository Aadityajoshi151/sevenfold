# Sevenfold

A native macOS app for 7-Zip: browse, extract and create archives with a
modern Mac interface and Finder integration. It uses the official `7zz`
console program from [7-zip.org](https://www.7-zip.org) as its engine.

> Status: feature-complete first version.

## Features

- Browse archives (7z, zip, rar, tar, gz, xz, bz2, iso and everything else 7-Zip reads)
- Extract everything or only selected files, drag files out to Finder
- Create 7z / zip / tar / gz / bz2 / xz archives: compression level, AES-256
  password, encrypted file names (7z), split volumes
- Test, add to and delete from existing archives
- Finder: double-click to open (Settings → Default App), right-click actions:
  Compress, Extract Here, Extract to Folder, Test Archive, Open in Sevenfold

## Installing

Download the `.dmg` from Releases, open it and drag Sevenfold to Applications.

Sevenfold isn't signed with a paid Apple developer certificate, so macOS blocks
the first launch. Open it once, then go to System Settings → Privacy & Security
and click **Open Anyway**. Or, in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/Sevenfold.app
```

### Finder right-click actions

Select files in Finder, right-click, and look under **Quick Actions** or
**Services**. If the Sevenfold items are missing, turn them on in
System Settings → Keyboard → Keyboard Shortcuts → Services → Files and Folders.
macOS only picks them up for apps in Applications that have been launched once.

## Requirements

- macOS 14 Sonoma or later (Apple Silicon or Intel)
- To build: Xcode 15 or later

## Repository layout

```
Packages/SevenZipKit/   Swift package wrapping 7zz (list, extract, test, create, add, delete)
scripts/fetch-7zz.sh    downloads the official 7zz into Vendor/
scripts/run.sh          builds a Debug copy and launches it
App/                    the SwiftUI app
project.yml             XcodeGen spec (the .xcodeproj is generated, not committed)
```

## Building

You need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
brew install xcodegen
scripts/run.sh                 # fetches 7zz if needed, builds, launches
scripts/run.sh ~/Downloads/some.7z   # ...and opens an archive
```

To work in Xcode instead: `scripts/fetch-7zz.sh && xcodegen && open Sevenfold.xcodeproj`.
Re-run `xcodegen` after adding or removing source files.

## Releasing

Push a version tag; GitHub Actions builds a universal `.dmg` and publishes it:

```sh
git tag v0.1.0 && git push origin v0.1.0
```

To build the same `.dmg` locally: `scripts/make-dmg.sh 0.1.0` (output in `dist/`).

## Engine tests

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
