import XCTest
@testable import SevenZipKit

/// Pure parsing tests; these run without 7zz installed.
final class ListingParserTests: XCTestCase {
    let sevenZipListing = """
    7-Zip (z) 26.06 (arm64) : Copyright (c) 1999-2026 Igor Pavlov : 2026-01-01

    Scanning the drive for archives:
    1 file, 1234 bytes (2 KiB)

    Listing archive: test.7z

    --
    Path = test.7z
    Type = 7z
    Physical Size = 1234
    Headers Size = 200
    Method = LZMA2:12
    Solid = +
    Blocks = 1

    ----------
    Path = docs
    Size = 0
    Packed Size = 0
    Modified = 2024-05-01 10:20:30.1234567
    Attributes = D drwxr-xr-x
    CRC =
    Encrypted = -
    Method =
    Block =

    Path = docs/read me.txt
    Size = 12
    Packed Size = 40
    Modified = 2024-05-01 10:20:30
    Attributes = A -rw-r--r--
    CRC = 3610A686
    Encrypted = +
    Method = LZMA2:12 7zAES:19
    Block = 0

    """

    func testParsesArchiveInfo() throws {
        let listing = try ListingParser.parse(sevenZipListing)
        XCTAssertEqual(listing.info.type, "7z")
        XCTAssertEqual(listing.info.physicalSize, 1234)
        XCTAssertTrue(listing.info.isSolid)
        XCTAssertEqual(listing.info.method, "LZMA2:12")
    }

    func testParsesEntries() throws {
        let listing = try ListingParser.parse(sevenZipListing)
        XCTAssertEqual(listing.entries.count, 2)

        let folder = listing.entries[0]
        XCTAssertEqual(folder.path, "docs")
        XCTAssertTrue(folder.isDirectory)
        XCTAssertNil(folder.crc)
        XCTAssertNotNil(folder.modified, "fractional seconds should still parse")

        let file = listing.entries[1]
        XCTAssertEqual(file.path, "docs/read me.txt")
        XCTAssertEqual(file.name, "read me.txt")
        XCTAssertEqual(file.parentPath, "docs")
        XCTAssertFalse(file.isDirectory)
        XCTAssertEqual(file.size, 12)
        XCTAssertEqual(file.packedSize, 40)
        XCTAssertEqual(file.crc, "3610A686")
        XCTAssertTrue(file.isEncrypted)
        XCTAssertTrue(listing.hasEncryptedEntries)
    }

    func testZipFolderFlagAndCRLF() throws {
        let zip = "--\r\nPath = a.zip\r\nType = zip\r\n\r\n----------\r\nPath = photos/\r\nFolder = +\r\nSize = 0\r\n\r\nPath = photos/cat.jpg\r\nFolder = -\r\nSize = 5\r\n"
        let listing = try ListingParser.parse(zip)
        XCTAssertEqual(listing.info.type, "zip")
        XCTAssertEqual(listing.entries.map(\.path), ["photos", "photos/cat.jpg"])
        XCTAssertEqual(listing.entries.map(\.isDirectory), [true, false])
    }

    func testNoArchiveSectionThrows() {
        XCTAssertThrowsError(try ListingParser.parse("garbage"))
    }
}

final class ArchiveTreeTests: XCTestCase {
    func testSynthesisesMissingFolders() {
        let tree = ArchiveTree(entries: [
            ArchiveEntry(path: "a/b/c.txt", isDirectory: false, size: 3),
            ArchiveEntry(path: "a/z.txt", isDirectory: false, size: 4),
            ArchiveEntry(path: "root.txt", isDirectory: false, size: 1),
        ])

        XCTAssertEqual(tree.children(of: "").map(\.path), ["a", "root.txt"], "folders first")
        XCTAssertEqual(tree.children(of: "a").map(\.path), ["a/b", "a/z.txt"])
        XCTAssertTrue(tree.entry(at: "a/b")!.isImplicit)
        XCTAssertEqual(tree.totalSize(of: "a"), 7)
        XCTAssertEqual(tree.descendants(of: "a").count, 3)
    }

    func testNaturalSortOrder() {
        let tree = ArchiveTree(entries: ["file10.txt", "file2.txt", "File1.txt"].map {
            ArchiveEntry(path: $0, isDirectory: false)
        })
        XCTAssertEqual(tree.children(of: "").map(\.name), ["File1.txt", "file2.txt", "file10.txt"])
    }
}

final class ProgressParserTests: XCTestCase {
    func testParsesSegments() {
        let p = ProgressParser.parseSegment("  45% 3 - docs/a.txt")
        XCTAssertEqual(p?.fraction, 0.45)
        XCTAssertEqual(p?.currentFile, "docs/a.txt")

        XCTAssertEqual(ProgressParser.parseSegment("  0%")?.fraction, 0)
        XCTAssertNil(ProgressParser.parseSegment("  0%")?.currentFile)
        XCTAssertEqual(ProgressParser.parseSegment(" 12% + new file.png")?.currentFile, "new file.png")
        XCTAssertNil(ProgressParser.parseSegment("Everything is Ok"))
    }

    func testHandlesChunksSplitAnywhere() {
        let parser = ProgressParser()
        let backspaces = String(repeating: "\u{8}", count: 4)
        let stream = Array("  5% 1 - नमस्ते.txt\(backspaces) 80% 2 - b.txt\(backspaces)".utf8)

        var results: [SevenZipProgress] = []
        // Feed one byte at a time, which also splits multi-byte UTF-8 characters.
        for byte in stream { results += parser.feed(Data([byte])) }

        XCTAssertEqual(results.map(\.fraction), [0.05, 0.80])
        XCTAssertEqual(results.map(\.currentFile), ["नमस्ते.txt", "b.txt"])
    }
}

final class ErrorClassificationTests: XCTestCase {
    func testSuccessAndWarning() {
        XCTAssertNil(SevenZipError.classify(exitCode: 0, output: "", passwordProvided: false))
        XCTAssertNil(SevenZipError.classify(exitCode: 1, output: "WARNING: x", passwordProvided: false))
    }

    func testPasswordErrors() {
        let msg = "ERROR: x.7z\nCan not open encrypted archive. Wrong password?"
        XCTAssertEqual(SevenZipError.classify(exitCode: 2, output: msg, passwordProvided: false), .passwordRequired)
        XCTAssertEqual(SevenZipError.classify(exitCode: 2, output: msg, passwordProvided: true), .wrongPassword)
    }

    func testNotAnArchive() {
        XCTAssertEqual(
            SevenZipError.classify(exitCode: 2, output: "ERROR: a.txt\nCan not open the file as archive", passwordProvided: false),
            .notAnArchive
        )
    }

    func testGenericFailureKeepsMessage() {
        let error = SevenZipError.classify(exitCode: 2, output: "  ERROR: disk full  \n\n", passwordProvided: false)
        XCTAssertEqual(error, .failed(exitCode: 2, message: "ERROR: disk full"))
    }
}
