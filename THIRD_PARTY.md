# Third-party software

## 7-Zip

Sevenfold bundles `7zz`, the official 7-Zip console program for macOS, unmodified.
Sevenfold runs it as a separate program and does not link to its code.

- Author: Igor Pavlov
- Website: https://www.7-zip.org
- Licence: GNU LGPL, with some parts under the BSD 3-clause licence, plus the
  unRAR licence restriction for the RAR decompression code.

The unRAR restriction means the RAR decompression code may not be used to
develop a RAR-compatible archiver. Sevenfold only extracts RAR files and does
not create them.

The full licence text ships inside the app bundle (`7-Zip-License.txt`) and is
downloaded alongside the binary by `scripts/fetch-7zz.sh`.

"7-Zip" is a trademark of Igor Pavlov. Sevenfold is an independent project and
is not affiliated with or endorsed by the 7-Zip project.
