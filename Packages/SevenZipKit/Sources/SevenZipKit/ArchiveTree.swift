import Foundation

/// Folder-by-folder view of an archive's flat entry list, for browsing.
/// Adds folders that only exist implicitly (zip files often omit them).
public struct ArchiveTree: Sendable {
    private let entriesByPath: [String: ArchiveEntry]
    private let childrenByParent: [String: [ArchiveEntry]]

    public init(entries: [ArchiveEntry]) {
        var byPath: [String: ArchiveEntry] = [:]
        for entry in entries where !entry.path.isEmpty {
            // If a path appears twice (e.g. an update appended to a tar), the last one wins.
            byPath[entry.path] = entry
        }

        // Synthesise any missing ancestor folders.
        for entry in Array(byPath.values) {
            var parent = entry.parentPath
            while !parent.isEmpty {
                if byPath[parent] == nil {
                    byPath[parent] = ArchiveEntry(path: parent, isDirectory: true, isImplicit: true)
                }
                parent = byPath[parent]!.parentPath
            }
        }

        var children: [String: [ArchiveEntry]] = [:]
        for entry in byPath.values {
            children[entry.parentPath, default: []].append(entry)
        }
        for key in children.keys {
            children[key]?.sort(by: ArchiveTree.defaultOrder)
        }

        self.entriesByPath = byPath
        self.childrenByParent = children
    }

    /// Folders first, then case-insensitive natural name order (like Finder).
    public static func defaultOrder(_ a: ArchiveEntry, _ b: ArchiveEntry) -> Bool {
        if a.isDirectory != b.isDirectory { return a.isDirectory }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    /// Direct children of a folder. Pass "" for the archive root.
    public func children(of folder: String) -> [ArchiveEntry] {
        childrenByParent[ArchiveEntry.normalize(folder)] ?? []
    }

    public func entry(at path: String) -> ArchiveEntry? {
        entriesByPath[ArchiveEntry.normalize(path)]
    }

    /// All files and folders below a folder, at any depth.
    public func descendants(of folder: String) -> [ArchiveEntry] {
        var result: [ArchiveEntry] = []
        var stack = [ArchiveEntry.normalize(folder)]
        while let current = stack.popLast() {
            for child in children(of: current) {
                result.append(child)
                if child.isDirectory { stack.append(child.path) }
            }
        }
        return result
    }

    /// Total uncompressed size of everything under a folder.
    public func totalSize(of folder: String) -> UInt64 {
        descendants(of: folder).reduce(0) { $0 + ($1.size ?? 0) }
    }
}
