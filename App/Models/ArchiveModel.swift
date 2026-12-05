import AppKit
import Observation
import SevenZipKit

/// One row in the file table.
struct Row: Identifiable, Hashable {
    let entry: ArchiveEntry
    /// For folders: total size of everything inside.
    let size: UInt64
    /// True while searching: show the path inside the archive, not just the name.
    let showsFullPath: Bool

    var id: String { entry.path }
    var displayName: String { showsFullPath ? entry.path : entry.name }
    var packed: UInt64 { entry.packedSize ?? 0 }
    var modified: Date { entry.modified ?? .distantPast }
    var crc: String { entry.crc ?? "" }
    var encryptedKey: Int { entry.isEncrypted ? 1 : 0 }
}

/// Sheets shown over an archive window. Each value gets a fresh id, so
/// replacing one sheet with another always dismisses and re-presents cleanly.
struct Modal: Identifiable {
    enum Kind {
        case progress
        case password(wrong: Bool)
        case extract(selection: [String])
        case confirmDelete(paths: [String])
        case message(title: String, text: String)
    }

    let id = UUID()
    let kind: Kind
}

@MainActor
@Observable
final class ArchiveModel {
    enum LoadState {
        case loading
        case locked // header-encrypted archive, waiting for a password
        case loaded
        case failed(String)
    }

    let url: URL
    private(set) var state: LoadState = .loading
    private(set) var listing: ArchiveListing?
    private(set) var tree: ArchiveTree = ArchiveTree(entries: [])
    private var folderSizes: [String: UInt64] = [:]

    // Browsing
    private(set) var currentFolder: String = ""
    var selection: Set<String> = []
    var searchText: String = ""
    var sortOrder: [KeyPathComparator<Row>] = [KeyPathComparator(\Row.displayName, comparator: String.StandardComparator.localizedStandard)]

    // Sheets
    var modal: Modal?

    // Running operation
    private(set) var jobTitle: String = ""
    private(set) var progress: Double = 0
    private(set) var progressFile: String?
    private var jobID: UUID?
    private var jobTask: Task<Void, Never>?

    private var engine: SevenZip?
    private var password: String?
    /// True when the file names themselves are encrypted (7z with -mhe).
    private var headersEncrypted: Bool = false
    private var passwordRetry: (() -> Void)?

    init(url: URL) {
        self.url = url
    }

    var isLoaded: Bool {
        if case .loaded = state { return true }
        return false
    }

    var isBusy: Bool { jobID != nil }

    /// 7-Zip can update 7z, zip and tar archives, but not RAR, ISO, split archives etc.
    var canModify: Bool {
        guard isLoaded, let info = listing?.info, !info.isMultiVolume else { return false }
        return editableFormat != nil
    }

    private var editableFormat: ArchiveFormat? {
        switch listing?.info.type?.lowercased() {
        case "7z": return .sevenZip
        case "zip": return .zip
        case "tar": return .tar
        default: return nil
        }
    }

    // MARK: - Loading

    func load() {
        if engine == nil { engine = try? SevenZip() }
        guard let engine else {
            state = .failed("The 7-Zip engine (7zz) was not found. Reinstall Sevenfold, or run `brew install sevenzip`.")
            return
        }

        state = .loading
        let archive = url
        let password = password
        Task {
            do {
                let listing = try await engine.list(archive: archive, password: password)
                apply(listing)
            } catch SevenZipError.passwordRequired {
                state = .locked
                headersEncrypted = true
                askPassword(wrong: false) { [weak self] in self?.load() }
            } catch SevenZipError.wrongPassword {
                state = .locked
                askPassword(wrong: true) { [weak self] in self?.load() }
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func apply(_ listing: ArchiveListing) {
        self.listing = listing
        tree = ArchiveTree(entries: listing.entries)

        var sizes: [String: UInt64] = [:]
        for entry in tree.descendants(of: "") where !entry.isDirectory {
            var folder = entry.parentPath
            while !folder.isEmpty {
                sizes[folder, default: 0] += entry.size ?? 0
                folder = ArchiveEntry(path: folder, isDirectory: true).parentPath
            }
        }
        folderSizes = sizes
        state = .loaded
    }

    // MARK: - Browsing

    var rows: [Row] {
        let searching = !searchText.isEmpty
        let source = searching
            ? tree.descendants(of: currentFolder).filter { $0.name.localizedCaseInsensitiveContains(searchText) }
            : tree.children(of: currentFolder)

        let rows = source.map { entry in
            Row(
                entry: entry,
                size: entry.isDirectory ? (folderSizes[entry.path] ?? 0) : (entry.size ?? 0),
                showsFullPath: searching
            )
        }
        return rows.sorted { a, b in
            if a.entry.isDirectory != b.entry.isDirectory { return a.entry.isDirectory }
            for comparator in sortOrder {
                let result = comparator.compare(a, b)
                if result != .orderedSame { return result == .orderedAscending }
            }
            return false
        }
    }

    /// Root first: [("archive.7z", ""), ("docs", "docs"), ("img", "docs/img")]
    var breadcrumbs: [(name: String, path: String)] {
        var crumbs = [(name: url.lastPathComponent, path: "")]
        var path = ""
        for part in currentFolder.split(separator: "/") {
            path = path.isEmpty ? String(part) : path + "/" + part
            crumbs.append((name: String(part), path: path))
        }
        return crumbs
    }

    func navigate(to folder: String) {
        currentFolder = folder
        selection = []
        searchText = ""
    }

    func goUp() {
        guard !currentFolder.isEmpty else { return }
        let parent = ArchiveEntry(path: currentFolder, isDirectory: true).parentPath
        let previous = currentFolder
        navigate(to: parent)
        selection = [previous]
    }

    /// Double-click / Return: enter a folder, or open files with their default app.
    func openItems(_ ids: Set<String>) {
        let entries = ids.compactMap { tree.entry(at: $0) }
        if entries.count == 1, let only = entries.first, only.isDirectory {
            navigate(to: only.path)
            return
        }
        let files = entries.filter { !$0.isDirectory }
        if !files.isEmpty { view(files) }
    }

    var selectedSize: UInt64 {
        rows.filter { selection.contains($0.id) }.reduce(0) { $0 + $1.size }
    }

    // MARK: - Actions

    func showExtract(selectionOnly: Bool) {
        let paths = selectionOnly ? Array(selection) : []
        modal = Modal(kind: .extract(selection: paths))
    }

    func extract(entries: [String]?, to destination: URL, overwrite: OverwriteMode, keepFolders: Bool, revealWhenDone: Bool) {
        let archive = url
        let entries = entries.map(expandedPaths)
        run("Extracting") { engine, password, progress in
            try await engine.extract(
                archive: archive,
                to: destination,
                entries: entries,
                password: password,
                overwrite: overwrite,
                keepFolderStructure: keepFolders,
                progress: progress
            )
        } onSuccess: { _ in
            if revealWhenDone {
                NSWorkspace.shared.activateFileViewerSelecting([destination])
            }
        }
    }

    /// Extracts files to a temporary folder and opens them with their default apps.
    func view(_ entries: [ArchiveEntry]) {
        let archive = url
        let folder = TempFiles.newFolder()
        let paths = entries.map(\.path)
        let title = entries.count == 1 ? "Opening \(entries[0].name)" : "Opening \(entries.count) files"

        run(title) { engine, password, progress in
            try await engine.extract(
                archive: archive,
                to: folder,
                entries: paths,
                password: password,
                overwrite: .overwrite,
                progress: progress
            )
        } onSuccess: { _ in
            for path in paths {
                NSWorkspace.shared.open(folder.appendingPathComponent(path))
            }
        }
    }

    func testArchive() {
        let archive = url
        let name = url.lastPathComponent
        run("Testing") { engine, password, progress in
            try await engine.test(archive: archive, password: password, progress: progress)
        } onSuccess: { [weak self] outcome in
            if outcome.warnings == nil {
                self?.modal = Modal(kind: .message(
                    title: "No errors found",
                    text: "Every file in \(name) passed its integrity check."
                ))
            }
        }
    }

    /// Adds files from Finder into the folder currently shown.
    func add(_ urls: [URL]) {
        guard canModify, let format = editableFormat else { return }
        let urls = urls.filter {
            !$0.path.hasPrefix(TempFiles.root.path) && $0.standardizedFileURL != url.standardizedFileURL
        }
        guard !urls.isEmpty else { return }

        // 7-Zip adds items relative to one parent folder, so group by parent.
        let groups = Array(Dictionary(grouping: urls) { $0.deletingLastPathComponent().standardizedFileURL }.values)
        let archive = url
        let folder = currentFolder
        let encryptNames = headersEncrypted

        run("Adding") { engine, password, progress in
            var warnings: [String] = []
            for group in groups {
                let options = CompressionOptions(format: format, password: password, encryptFileNames: encryptNames)
                let outcome = try await engine.add(items: group, to: archive, inFolder: folder, options: options, progress: progress)
                if let text = outcome.warnings { warnings.append(text) }
            }
            return OperationOutcome(warnings: warnings.isEmpty ? nil : warnings.joined(separator: "\n"))
        } onSuccess: { [weak self] _ in
            self?.refresh()
        }
    }

    func confirmDeleteSelection() {
        guard canModify, !selection.isEmpty else { return }
        modal = Modal(kind: .confirmDelete(paths: selection.sorted()))
    }

    func delete(_ paths: [String]) {
        modal = nil
        let archive = url
        let entries = expandedPaths(paths)
        run("Deleting") { engine, password, _ in
            try await engine.delete(entries: entries, from: archive, password: password)
        } onSuccess: { [weak self] _ in
            self?.refresh()
        }
    }

    /// Re-reads the archive after a change, staying in the same folder.
    func refresh() {
        guard let engine else { return }
        let archive = url
        let password = password
        Task {
            do {
                let listing = try await engine.list(archive: archive, password: password)
                apply(listing)
                selection = []
                if !currentFolder.isEmpty, tree.entry(at: currentFolder) == nil {
                    navigate(to: "")
                }
            } catch {
                modal = Modal(kind: .message(title: "Couldn't reload the archive", text: error.localizedDescription))
            }
        }
    }

    /// Folders that exist only implicitly (common in zip files) have no entry
    /// 7-Zip could match, so replace them with their real contents.
    private func expandedPaths(_ paths: [String]) -> [String] {
        paths.flatMap { path -> [String] in
            guard let entry = tree.entry(at: path) else { return [path] }
            if !entry.isImplicit { return [entry.path] }
            return expandedPaths(tree.children(of: entry.path).map(\.path))
        }
    }

    /// Payload for dragging a row out to Finder.
    func dragItem(for row: Row) -> ArchiveDragItem {
        ArchiveDragItem(
            executable: engine?.executable ?? URL(fileURLWithPath: "/usr/bin/false"),
            archive: url,
            password: password,
            paths: expandedPaths([row.entry.path]),
            relativePath: row.entry.path
        )
    }

    func cancelJob() {
        jobTask?.cancel()
    }

    // MARK: - Passwords

    func submitPassword(_ value: String) {
        password = value
        modal = nil
        let retry = passwordRetry
        passwordRetry = nil
        retry?()
    }

    func cancelPassword() {
        modal = nil
        passwordRetry = nil
    }

    /// From the "Enter Password…" button on a locked archive.
    func promptForPassword() {
        askPassword(wrong: false) { [weak self] in self?.load() }
    }

    private func askPassword(wrong: Bool, retry: @escaping () -> Void) {
        passwordRetry = retry
        modal = Modal(kind: .password(wrong: wrong))
    }

    // MARK: - Running operations

    private func run(
        _ title: String,
        operation: @escaping @Sendable (SevenZip, String?, @escaping ProgressHandler) async throws -> OperationOutcome,
        onSuccess: @escaping (OperationOutcome) -> Void = { _ in }
    ) {
        guard let engine, jobID == nil else { return }

        let id = UUID()
        jobID = id
        jobTitle = title
        progress = 0
        progressFile = nil
        modal = Modal(kind: .progress)

        let password = password
        let handler: ProgressHandler = { [weak self] update in
            Task { @MainActor in
                guard let self, self.jobID == id else { return }
                self.progress = update.fraction
                if let file = update.currentFile { self.progressFile = file }
            }
        }

        jobTask = Task { [weak self] in
            do {
                let outcome = try await operation(engine, password, handler)
                guard let self else { return }
                self.finishJob()
                onSuccess(outcome)
                if let warnings = outcome.warnings {
                    self.modal = Modal(kind: .message(title: "\(title) finished with warnings", text: warnings))
                }
            } catch let error where error is CancellationError || (error as? SevenZipError) == .cancelled {
                self?.finishJob()
            } catch let error as SevenZipError where error == .passwordRequired || error == .wrongPassword {
                guard let self else { return }
                self.finishJob()
                self.askPassword(wrong: error == .wrongPassword) { [weak self] in
                    self?.run(title, operation: operation, onSuccess: onSuccess)
                }
            } catch {
                guard let self else { return }
                self.finishJob()
                self.modal = Modal(kind: .message(title: "\(title) failed", text: error.localizedDescription))
            }
        }
    }

    private func finishJob() {
        jobID = nil
        jobTask = nil
        if case .progress = modal?.kind { modal = nil }
    }
}
