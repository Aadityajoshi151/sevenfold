import AppKit
import SevenZipKit
import UniformTypeIdentifiers

enum Fmt {
    static func bytes(_ count: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: count), countStyle: .file)
    }

    static func date(_ date: Date) -> String {
        date.formatted(date: .numeric, time: .shortened)
    }

    /// "42%" — packed size as a share of the original.
    static func ratio(packed: UInt64, size: UInt64) -> String? {
        guard size > 0, packed > 0 else { return nil }
        return (Double(packed) / Double(size)).formatted(.percent.precision(.fractionLength(0)))
    }
}

/// Finder icons for archive entries, cached per file extension.
@MainActor
enum FileIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for entry: ArchiveEntry) -> NSImage {
        let key = entry.isDirectory ? "/folder" : (entry.name as NSString).pathExtension.lowercased()
        if let cached = cache[key] { return cached }

        let type: UTType = entry.isDirectory ? .folder : (UTType(filenameExtension: key) ?? .data)
        let image = NSWorkspace.shared.icon(for: type)
        cache[key] = image
        return image
    }
}

enum ArchiveNaming {
    private static let archiveExtensions: Set<String> = [
        "7z", "zip", "rar", "tar", "gz", "tgz", "bz2", "tbz2", "xz", "txz", "iso", "cab", "arj", "lzh", "z",
        "zst", "lzma", "wim", "dmg", "cpio", "rpm", "deb",
    ]

    /// Second and later parts of split archives (".002", ".part2.rar"), which
    /// 7-Zip opens through the first part.
    static func isFollowUpVolume(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext.count == 3, ext.allSatisfy(\.isNumber) { return ext != "001" }
        if ext == "rar" {
            let stem = (url.deletingPathExtension().lastPathComponent as NSString).pathExtension.lowercased()
            if stem.hasPrefix("part"), let number = Int(stem.dropFirst(4)) { return number > 1 }
        }
        return false
    }

    /// Decides whether a dropped/opened file should be browsed (archive)
    /// or compressed (anything else, including folders).
    static func isArchive(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return false
        }
        let ext = url.pathExtension.lowercased()
        if archiveExtensions.contains(ext) || (ext.count == 3 && ext.allSatisfy(\.isNumber)) { return true }
        if let type = UTType(filenameExtension: ext), type.conforms(to: .archive) {
            return true
        }
        return false
    }

    /// "photos.tar.gz" -> "photos", "backup.7z.001" -> "backup", "film.part1.rar" -> "film".
    static func baseName(of url: URL) -> String {
        var name = url.lastPathComponent
        while true {
            let ext = (name as NSString).pathExtension.lowercased()
            let isVolumeNumber = !ext.isEmpty && ext.allSatisfy(\.isNumber)
            let isPart = ext.hasPrefix("part") && ext.dropFirst(4).allSatisfy(\.isNumber) && ext.count > 4
            guard archiveExtensions.contains(ext) || isVolumeNumber || isPart else { break }
            let stripped = (name as NSString).deletingPathExtension
            if stripped.isEmpty { break }
            name = stripped
        }
        return name
    }
}

/// Where files are extracted to when you double-click them to open.
enum TempFiles {
    static let root = FileManager.default.temporaryDirectory.appendingPathComponent("Sevenfold", isDirectory: true)

    static func newFolder() -> URL {
        root.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }
}
