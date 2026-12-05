import AppKit
import Observation
import SevenZipKit

/// State for the "New Archive" window.
@MainActor
@Observable
final class CompressModel {
    enum SplitSize: String, CaseIterable, Identifiable {
        case none, mb100, mb700, gb1, fat32, custom
        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .none: return "Don't split"
            case .mb100: return "100 MB"
            case .mb700: return "700 MB (CD)"
            case .gb1: return "1 GB"
            case .fat32: return "4 GB (FAT32)"
            case .custom: return "Custom…"
            }
        }

        func bytes(customMB: Int) -> UInt64? {
            let mb: UInt64 = 1_000_000
            switch self {
            case .none: return nil
            case .mb100: return 100 * mb
            case .mb700: return 700 * mb
            case .gb1: return 1_000 * mb
            case .fat32: return 4_294_967_295 // largest file FAT32 allows
            case .custom: return customMB > 0 ? UInt64(customMB) * mb : nil
            }
        }
    }

    let items: [URL]

    var name: String
    var folder: URL
    var format: ArchiveFormat {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: "compress.format") }
    }
    var level: CompressionLevel {
        didSet { UserDefaults.standard.set(level.rawValue, forKey: "compress.level") }
    }
    var password: String = ""
    var confirmPassword: String = ""
    var encryptFileNames: Bool = true
    var split: SplitSize = .none
    var customSplitMB: Int = 500
    var revealWhenDone: Bool {
        didSet { UserDefaults.standard.set(revealWhenDone, forKey: "compress.reveal") }
    }

    private(set) var isRunning: Bool = false
    private(set) var progress: Double = 0
    private(set) var currentFile: String?
    private(set) var errorMessage: String?
    private var task: Task<Void, Never>?

    /// Called with the new archive's URL after success (the window closes itself).
    var onFinished: ((URL) -> Void)?

    init(items: [URL]) {
        self.items = items
        let parent = items.first?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
        folder = parent

        let defaults = UserDefaults.standard
        format = defaults.string(forKey: "compress.format").flatMap(ArchiveFormat.init(rawValue:)) ?? .sevenZip
        level = CompressionLevel(rawValue: defaults.object(forKey: "compress.level") as? Int ?? 5) ?? .normal
        revealWhenDone = defaults.object(forKey: "compress.reveal") as? Bool ?? true

        let base: String
        if items.count == 1, let only = items.first {
            base = CompressModel.isDirectory(only) ? only.lastPathComponent : only.deletingPathExtension().lastPathComponent
        } else {
            base = parent.lastPathComponent.isEmpty ? "Archive" : parent.lastPathComponent
        }
        name = base

        // Single-file formats only make sense for one file.
        if format.isSingleFileOnly && !(items.count == 1 && !CompressModel.isDirectory(items[0])) {
            format = .sevenZip
        }
        name = uniqueName(base)
    }

    // MARK: - Derived

    var archiveURL: URL {
        let ext = "." + format.fileExtension
        let fileName = name.lowercased().hasSuffix(ext) ? name : name + ext
        return folder.appendingPathComponent(fileName)
    }

    var summary: String {
        if items.count == 1 { return items[0].lastPathComponent }
        return "\(items.count) items from “\(folder.lastPathComponent)”"
    }

    func isAllowed(_ candidate: ArchiveFormat) -> Bool {
        !candidate.isSingleFileOnly || (items.count == 1 && !CompressModel.isDirectory(items[0]))
    }

    /// Why the Compress button is disabled, if it is.
    var problem: String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter a name for the archive." }
        if name.contains("/") || name.contains(":") { return "The name can't contain “/” or “:”." }
        if Set(items.map { $0.deletingLastPathComponent().standardizedFileURL }).count > 1 {
            return "All items must come from the same folder."
        }
        if !isAllowed(format) { return "\(format.displayName) can only compress a single file." }
        if exists(archiveURL) { return "“\(archiveURL.lastPathComponent)” already exists in this folder." }
        if format.supportsPassword, !password.isEmpty, password != confirmPassword {
            return "The passwords don't match."
        }
        if split == .custom, customSplitMB <= 0 { return "Enter a split size in MB." }
        return nil
    }

    // MARK: - Actions

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            folder = url
        }
    }

    func compress() {
        guard problem == nil, !isRunning else { return }

        let target = archiveURL
        let usePassword = format.supportsPassword && !password.isEmpty
        let options = CompressionOptions(
            format: format,
            level: level,
            password: usePassword ? password : nil,
            encryptFileNames: usePassword && encryptFileNames,
            volumeSize: split.bytes(customMB: customSplitMB)
        )
        let items = items

        isRunning = true
        progress = 0
        currentFile = nil
        errorMessage = nil

        task = Task {
            do {
                let engine = try SevenZip()
                let outcome = try await engine.create(archive: target, from: items, options: options) { [weak self] update in
                    Task { @MainActor in
                        self?.progress = update.fraction
                        if let file = update.currentFile { self?.currentFile = file }
                    }
                }
                isRunning = false
                if let warnings = outcome.warnings {
                    errorMessage = "Finished with warnings:\n\(warnings)"
                }
                let created = FileManager.default.fileExists(atPath: target.path) ? target : URL(fileURLWithPath: target.path + ".001")
                if revealWhenDone {
                    NSWorkspace.shared.activateFileViewerSelecting([created])
                }
                if outcome.warnings == nil { onFinished?(created) }
            } catch {
                isRunning = false
                removePartialOutput(target)
                let cancelled = error is CancellationError || (error as? SevenZipError) == .cancelled
                if !cancelled { errorMessage = error.localizedDescription }
            }
        }
    }

    func cancel() {
        task?.cancel()
    }

    // MARK: - Helpers

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// The archive itself, or its first volume when splitting.
    private func exists(_ url: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: url.path) || fm.fileExists(atPath: url.path + ".001")
    }

    /// "Photos" -> "Photos 2" if "Photos.7z" is taken, and so on.
    private func uniqueName(_ base: String) -> String {
        var candidate = base
        var n = 2
        while exists(folder.appendingPathComponent(candidate + "." + format.fileExtension)) {
            candidate = "\(base) \(n)"
            n += 1
        }
        return candidate
    }

    /// After a cancel or failure, delete the half-written archive and any volumes.
    private func removePartialOutput(_ archive: URL) {
        let fm = FileManager.default
        try? fm.removeItem(at: archive)
        let prefix = archive.lastPathComponent + "."
        let siblings = (try? fm.contentsOfDirectory(at: archive.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
        for file in siblings {
            let suffix = file.lastPathComponent.dropFirst(prefix.count)
            if file.lastPathComponent.hasPrefix(prefix), !suffix.isEmpty, suffix.allSatisfy(\.isNumber) {
                try? fm.removeItem(at: file)
            }
        }
    }
}
