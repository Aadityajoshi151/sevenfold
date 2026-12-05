import XCTest
@testable import SevenZipKit

/// End-to-end tests against a real 7zz. Skipped when 7zz isn't installed.
/// Run `brew install sevenzip`, or point SEVENFOLD_7ZZ at ../../Vendor/7zz.
final class IntegrationTests: XCTestCase {
    var sevenZip: SevenZip!
    var workDir: URL!
    var sourceDir: URL!

    override func setUpWithError() throws {
        guard let exe = SevenZipLocator.locate(bundle: Bundle(for: Self.self)) else {
            throw XCTSkip("7zz not found; install with `brew install sevenzip` or set SEVENFOLD_7ZZ")
        }
        sevenZip = SevenZip(executable: exe)

        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SevenZipKitTests-\(UUID().uuidString)")
        sourceDir = workDir.appendingPathComponent("source")
        let docs = sourceDir.appendingPathComponent("docs")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)

        try "hello world\n".write(to: docs.appendingPathComponent("read me.txt"), atomically: true, encoding: .utf8)
        try "नमस्ते\n".write(to: docs.appendingPathComponent("नमस्ते.txt"), atomically: true, encoding: .utf8)
        try "-dash".write(to: sourceDir.appendingPathComponent("-starts-with-dash.txt"), atomically: true, encoding: .utf8)
        try "junk".write(to: sourceDir.appendingPathComponent(".DS_Store"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
    }

    private var sourceItems: [URL] {
        get throws {
            try FileManager.default.contentsOfDirectory(at: sourceDir, includingPropertiesForKeys: nil)
        }
    }

    func testVersion() async throws {
        let version = try await sevenZip.version()
        XCTAssertTrue(version.hasPrefix("7-Zip"), version)
    }

    func testCreateListExtractRoundTrip() async throws {
        let archive = workDir.appendingPathComponent("plain.7z")
        try await sevenZip.create(archive: archive, from: try sourceItems)

        let listing = try await sevenZip.list(archive: archive)
        let paths = Set(listing.entries.map(\.path))
        XCTAssertTrue(paths.contains("docs/read me.txt"))
        XCTAssertTrue(paths.contains("docs/नमस्ते.txt"))
        XCTAssertTrue(paths.contains("-starts-with-dash.txt"))
        XCTAssertFalse(paths.contains(".DS_Store"), "mac junk should be excluded")

        let out = workDir.appendingPathComponent("out")
        try await sevenZip.extract(archive: archive, to: out, entries: ["docs/नमस्ते.txt"])
        let text = try String(contentsOf: out.appendingPathComponent("docs/नमस्ते.txt"), encoding: .utf8)
        XCTAssertEqual(text, "नमस्ते\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: out.appendingPathComponent("docs/read me.txt").path),
                       "only the selected entry should be extracted")

        try await sevenZip.test(archive: archive)
    }

    func testEncryptedHeaders() async throws {
        let archive = workDir.appendingPathComponent("secret.7z")
        let options = CompressionOptions(password: "s3cret", encryptFileNames: true)
        try await sevenZip.create(archive: archive, from: try sourceItems, options: options)

        do {
            _ = try await sevenZip.list(archive: archive)
            XCTFail("listing without a password should fail")
        } catch let error as SevenZipError {
            XCTAssertEqual(error, .passwordRequired)
        }

        do {
            _ = try await sevenZip.list(archive: archive, password: "nope")
            XCTFail("listing with a wrong password should fail")
        } catch let error as SevenZipError {
            XCTAssertEqual(error, .wrongPassword)
        }

        let listing = try await sevenZip.list(archive: archive, password: "s3cret")
        XCTAssertTrue(listing.hasEncryptedEntries)
    }

    func testEncryptedContentsOnlyNeedsPasswordToExtract() async throws {
        let archive = workDir.appendingPathComponent("contents.zip")
        let options = CompressionOptions(format: .zip, password: "pw")
        try await sevenZip.create(archive: archive, from: try sourceItems, options: options)

        // Names are visible without a password...
        let listing = try await sevenZip.list(archive: archive)
        XCTAssertTrue(listing.hasEncryptedEntries)

        // ...but extracting needs it.
        do {
            try await sevenZip.extract(archive: archive, to: workDir.appendingPathComponent("x1"))
            XCTFail("extract without password should fail")
        } catch let error as SevenZipError {
            XCTAssertEqual(error, .passwordRequired)
        }
        try await sevenZip.extract(archive: archive, to: workDir.appendingPathComponent("x2"), password: "pw")
    }

    func testProgressIsReported() async throws {
        let big = sourceDir.appendingPathComponent("big.bin")
        let bytes = (0..<8_000_000).map { _ in UInt8.random(in: 0...255) }
        try Data(bytes).write(to: big)

        let archive = workDir.appendingPathComponent("progress.7z")
        let collected = ProgressCollector()
        try await sevenZip.create(archive: archive, from: [big], options: CompressionOptions(level: .ultra)) {
            collected.add($0)
        }
        XCTAssertEqual(collected.values.last?.fraction, 1)
    }

    func testDeleteAndAdd() async throws {
        let archive = workDir.appendingPathComponent("edit.7z")
        try await sevenZip.create(archive: archive, from: try sourceItems)

        try await sevenZip.delete(entries: ["docs"], from: archive)
        var paths = try await sevenZip.list(archive: archive).entries.map(\.path)
        XCTAssertFalse(paths.contains { $0.hasPrefix("docs") })

        let extra = workDir.appendingPathComponent("extra.txt")
        try "added".write(to: extra, atomically: true, encoding: .utf8)
        try await sevenZip.add(items: [extra], to: archive)
        paths = try await sevenZip.list(archive: archive).entries.map(\.path)
        XCTAssertTrue(paths.contains("extra.txt"))
    }

    func testAddIntoSubfolderKeepsExistingFiles() async throws {
        let archive = workDir.appendingPathComponent("nested.7z")
        try await sevenZip.create(archive: archive, from: try sourceItems)

        let extra = workDir.appendingPathComponent("new.txt")
        try "nested".write(to: extra, atomically: true, encoding: .utf8)
        try await sevenZip.add(items: [extra], to: archive, inFolder: "docs/deeper")

        let paths = Set(try await sevenZip.list(archive: archive).entries.map(\.path))
        XCTAssertTrue(paths.contains("docs/deeper/new.txt"))
        XCTAssertTrue(paths.contains("docs/read me.txt"), "existing files must survive")
        XCTAssertTrue(paths.contains("docs/नमस्ते.txt"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: extra.path), "original must not be moved")
    }

    func testNotAnArchive() async throws {
        let notArchive = sourceDir.appendingPathComponent("docs/read me.txt")
        do {
            _ = try await sevenZip.list(archive: notArchive)
            XCTFail("expected failure")
        } catch let error as SevenZipError {
            XCTAssertEqual(error, .notAnArchive)
        }
    }

    func testSingleFileFormatsRejectFolders() async throws {
        do {
            try await sevenZip.create(
                archive: workDir.appendingPathComponent("x.gz"),
                from: [sourceDir.appendingPathComponent("docs")],
                options: CompressionOptions(format: .gzip)
            )
            XCTFail("expected failure")
        } catch SevenZipError.invalidOptions {
            // expected
        }
    }

    func testCancellationStopsProcess() async throws {
        let big = sourceDir.appendingPathComponent("huge.bin")
        let bytes = (0..<40_000_000).map { _ in UInt8.random(in: 0...255) }
        try Data(bytes).write(to: big)

        let archive = workDir.appendingPathComponent("cancel.7z")
        let task = Task {
            try await sevenZip.create(archive: archive, from: [big], options: CompressionOptions(level: .ultra))
        }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch let error as SevenZipError {
            XCTAssertEqual(error, .cancelled)
        }
    }
}

private final class ProgressCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [SevenZipProgress] = []
    func add(_ p: SevenZipProgress) { lock.lock(); storage.append(p); lock.unlock() }
    var values: [SevenZipProgress] { lock.lock(); defer { lock.unlock() }; return storage }
}
