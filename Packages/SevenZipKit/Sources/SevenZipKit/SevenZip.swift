import Foundation

public typealias ProgressHandler = @Sendable (SevenZipProgress) -> Void

/// High-level wrapper around the `7zz` command-line tool.
///
/// Every method runs 7zz as a separate process. Cancelling the calling Task
/// stops the process and throws `SevenZipError.cancelled`.
///
/// Note on passwords: 7-Zip only accepts them as a `-p` argument, so they are
/// briefly visible to other processes of the same user (e.g. via `ps`).
public struct SevenZip: Sendable {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    /// Uses the first `7zz` found by `SevenZipLocator`.
    public init() throws {
        guard let url = SevenZipLocator.locate() else { throw SevenZipError.executableNotFound }
        self.executable = url
    }

    // MARK: - Info

    /// The banner line, e.g. "7-Zip (z) 26.06 (arm64) : Copyright (c) 1999-2026 Igor Pavlov".
    public func version() async throws -> String {
        let result = try await ProcessRunner.run(executable: executable, arguments: [])
        return result.stdoutString
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("7-Zip") } ?? "7-Zip (unknown version)"
    }

    // MARK: - Reading

    public func list(archive: URL, password: String? = nil) async throws -> ArchiveListing {
        var args = ["l", "-slt", "-sccUTF-8"]
        args.append(readPasswordSwitch(password))
        args += ["--", archive.path]

        let result = try await ProcessRunner.run(executable: executable, arguments: args)
        try check(result, passwordProvided: hasPassword(password))
        return try ListingParser.parse(result.stdoutString)
    }

    /// Extracts the whole archive, or only `entries` (paths inside the archive;
    /// a folder path includes everything under it).
    @discardableResult
    public func extract(
        archive: URL,
        to destination: URL,
        entries: [String]? = nil,
        password: String? = nil,
        overwrite: OverwriteMode = .renameExtracted,
        keepFolderStructure: Bool = true,
        progress: ProgressHandler? = nil
    ) async throws -> OperationOutcome {
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        var args = [keepFolderStructure ? "x" : "e"]
        args += ["-o" + destination.path, overwrite.switchValue, "-y"]
        args += progressSwitches
        args.append(readPasswordSwitch(password))
        args.append("-spd") // entry names are literal, not wildcards
        args += ["--", archive.path]
        if let entries, !entries.isEmpty { args += entries }

        return try await runOperation(args, passwordProvided: hasPassword(password), progress: progress)
    }

    /// Verifies every file's checksum. Throws if anything is damaged.
    @discardableResult
    public func test(
        archive: URL,
        password: String? = nil,
        progress: ProgressHandler? = nil
    ) async throws -> OperationOutcome {
        var args = ["t"] + progressSwitches
        args.append(readPasswordSwitch(password))
        args += ["--", archive.path]
        return try await runOperation(args, passwordProvided: hasPassword(password), progress: progress)
    }

    // MARK: - Writing

    /// Creates a new archive from files and folders that share one parent folder.
    /// Items are stored by name, relative to that parent.
    @discardableResult
    public func create(
        archive: URL,
        from items: [URL],
        options: CompressionOptions = CompressionOptions(),
        progress: ProgressHandler? = nil
    ) async throws -> OperationOutcome {
        if FileManager.default.fileExists(atPath: archive.path) {
            throw SevenZipError.invalidOptions("\(archive.lastPathComponent) already exists.")
        }
        try validate(items: items, options: options)
        return try await add(items: items, to: archive, options: options, typeSwitch: "-t" + options.format.typeSwitch, progress: progress)
    }

    /// Adds files and folders (sharing one parent folder) to an existing archive.
    /// `folder` is a path inside the archive ("" = root); it is created if missing.
    /// Password and encryption settings in `options` apply to the newly added files.
    @discardableResult
    public func add(
        items: [URL],
        to archive: URL,
        inFolder folder: String = "",
        options: CompressionOptions = CompressionOptions(),
        progress: ProgressHandler? = nil
    ) async throws -> OperationOutcome {
        try validate(items: items, options: options, checkSingleFile: false)

        let folder = ArchiveEntry.normalize(folder)
        guard !folder.isEmpty, let top = folder.split(separator: "/").first else {
            return try await add(items: items, to: archive, options: options, typeSwitch: nil, progress: progress)
        }

        // 7-Zip stores paths relative to the working directory, so rebuild the
        // target folder structure in a staging area. On APFS copyItem makes
        // instant clones, so this costs no extra disk space for most files.
        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("SevenZipKit-stage-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: stage) }

        let target = stage.appendingPathComponent(folder, isDirectory: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        for item in items {
            try fm.copyItem(at: item, to: target.appendingPathComponent(item.lastPathComponent))
        }

        let stagedTop = stage.appendingPathComponent(String(top), isDirectory: true)
        return try await add(items: [stagedTop], to: archive, options: options, typeSwitch: nil, progress: progress)
    }

    /// Removes entries (paths inside the archive) from an existing archive.
    @discardableResult
    public func delete(
        entries: [String],
        from archive: URL,
        password: String? = nil
    ) async throws -> OperationOutcome {
        guard !entries.isEmpty else { return OperationOutcome(warnings: nil) }
        var args = ["d", "-sccUTF-8", "-spd"]
        // Only pass a real password here; a dummy one could leak into rewritten headers.
        if let password, !password.isEmpty { args.append("-p" + password) }
        args += ["--", archive.path] + entries
        return try await runOperation(args, passwordProvided: hasPassword(password), progress: nil)
    }

    // MARK: - Internals

    private var progressSwitches: [String] {
        // stdout carries only progress; messages are suppressed; errors stay on stderr.
        ["-bso0", "-bsp1", "-bse2", "-sccUTF-8"]
    }

    private func hasPassword(_ password: String?) -> Bool {
        !(password ?? "").isEmpty
    }

    /// For read operations: with no password we still pass a random one, so that
    /// 7-Zip fails fast with "wrong password" instead of prompting on stdin.
    /// For unencrypted archives the password is simply ignored.
    private func readPasswordSwitch(_ password: String?) -> String {
        if let password, !password.isEmpty { return "-p" + password }
        return "-p" + UUID().uuidString
    }

    private func validate(items: [URL], options: CompressionOptions, checkSingleFile: Bool = true) throws {
        guard !items.isEmpty else {
            throw SevenZipError.invalidOptions("Nothing selected to compress.")
        }
        let parents = Set(items.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        guard parents.count == 1 else {
            throw SevenZipError.invalidOptions("All items must be in the same folder.")
        }
        if checkSingleFile, options.format.isSingleFileOnly {
            var isDir: ObjCBool = false
            let ok = items.count == 1
                && FileManager.default.fileExists(atPath: items[0].path, isDirectory: &isDir)
                && !isDir.boolValue
            if !ok {
                throw SevenZipError.invalidOptions("\(options.format.displayName) can only compress a single file. Use 7z, ZIP or TAR for folders and multiple files.")
            }
        }
        if hasPassword(options.password), !options.format.supportsPassword {
            throw SevenZipError.invalidOptions("\(options.format.displayName) archives cannot be password-protected.")
        }
    }

    private func add(
        items: [URL],
        to archive: URL,
        options: CompressionOptions,
        typeSwitch: String?,
        progress: ProgressHandler?
    ) async throws -> OperationOutcome {
        var args = ["a"]
        if let typeSwitch { args.append(typeSwitch) }
        if options.format.supportsCompressionLevel {
            args.append("-mx=\(options.level.rawValue)")
        }
        if let password = options.password, !password.isEmpty {
            args.append("-p" + password)
            if options.format == .zip { args.append("-mem=AES256") } // default ZipCrypto is weak
            if options.encryptFileNames, options.format.supportsEncryptedFileNames { args.append("-mhe=on") }
        }
        if let volume = options.volumeSize, volume > 0 {
            args.append("-v\(volume)b")
        }
        if options.excludeMacJunk {
            args += ["-xr!.DS_Store", "-xr!__MACOSX", "-xr!._*"]
        }
        args += progressSwitches
        args += ["--", archive.path] + items.map { $0.lastPathComponent }

        let parent = items[0].deletingLastPathComponent()
        return try await runOperation(args, currentDirectory: parent, passwordProvided: true, progress: progress)
    }

    private func runOperation(
        _ args: [String],
        currentDirectory: URL? = nil,
        passwordProvided: Bool,
        progress: ProgressHandler?
    ) async throws -> OperationOutcome {
        let parser = ProgressParser()
        var onStdout: (@Sendable (Data) -> Void)? = nil
        if let progress {
            onStdout = { data in parser.feed(data).forEach(progress) }
        }
        let result = try await ProcessRunner.run(
            executable: executable,
            arguments: args,
            currentDirectory: currentDirectory,
            onStdout: onStdout
        )
        try check(result, passwordProvided: passwordProvided)
        if result.exitCode == 1 {
            let text = result.stderrString.trimmingCharacters(in: .whitespacesAndNewlines)
            return OperationOutcome(warnings: text.isEmpty ? "7-Zip finished with warnings." : text)
        }
        progress?(SevenZipProgress(fraction: 1, currentFile: nil))
        return OperationOutcome(warnings: nil)
    }

    private func check(_ result: ProcessResult, passwordProvided: Bool) throws {
        let output = result.stderrString + "\n" + result.stdoutString
        if let error = SevenZipError.classify(exitCode: result.exitCode, output: output, passwordProvided: passwordProvided) {
            throw error
        }
    }
}
