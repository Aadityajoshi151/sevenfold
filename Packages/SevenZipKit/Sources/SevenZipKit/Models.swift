import Foundation

/// One file or folder inside an archive.
public struct ArchiveEntry: Identifiable, Hashable, Sendable {
    public var id: String { path }

    /// Full path inside the archive, using "/" as separator, no trailing slash.
    public let path: String
    public let isDirectory: Bool
    public let size: UInt64?
    public let packedSize: UInt64?
    public let modified: Date?
    public let crc: String?
    public let isEncrypted: Bool
    public let method: String?
    public let attributes: String?
    /// True when the archive has no explicit record for this folder
    /// (common in zip files) and it was synthesised from child paths.
    public let isImplicit: Bool

    public var name: String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// Path of the containing folder, "" for the archive root.
    public var parentPath: String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    public init(
        path: String,
        isDirectory: Bool,
        size: UInt64? = nil,
        packedSize: UInt64? = nil,
        modified: Date? = nil,
        crc: String? = nil,
        isEncrypted: Bool = false,
        method: String? = nil,
        attributes: String? = nil,
        isImplicit: Bool = false
    ) {
        self.path = ArchiveEntry.normalize(path)
        self.isDirectory = isDirectory
        self.size = size
        self.packedSize = packedSize
        self.modified = modified
        self.crc = crc
        self.isEncrypted = isEncrypted
        self.method = method
        self.attributes = attributes
        self.isImplicit = isImplicit
    }

    static func normalize(_ path: String) -> String {
        var p = path.replacingOccurrences(of: "\\", with: "/")
        while p.hasPrefix("./") { p.removeFirst(2) }
        while p.hasSuffix("/") { p.removeLast() }
        return p
    }
}

/// Archive-level information (format, method, solid, etc.).
public struct ArchiveInfo: Hashable, Sendable {
    /// Raw key/value pairs from 7-Zip's technical listing, first value wins.
    public let properties: [String: String]

    public var type: String? { properties["Type"] }
    public var method: String? { properties["Method"] }
    public var physicalSize: UInt64? { properties["Physical Size"].flatMap { UInt64($0) } }
    public var isSolid: Bool { properties["Solid"] == "+" }
    public var isMultiVolume: Bool { properties["Multivolume"] == "+" }
    public var volumeCount: Int? { properties["Volumes"].flatMap { Int($0) } }

    public init(properties: [String: String]) {
        self.properties = properties
    }
}

public struct ArchiveListing: Sendable {
    public let info: ArchiveInfo
    public let entries: [ArchiveEntry]

    public init(info: ArchiveInfo, entries: [ArchiveEntry]) {
        self.info = info
        self.entries = entries
    }

    public var totalSize: UInt64 { entries.reduce(0) { $0 + ($1.size ?? 0) } }
    public var totalPackedSize: UInt64 { entries.reduce(0) { $0 + ($1.packedSize ?? 0) } }
    public var hasEncryptedEntries: Bool { entries.contains { $0.isEncrypted } }
}

/// Progress reported while 7-Zip works.
public struct SevenZipProgress: Hashable, Sendable {
    /// 0.0 ... 1.0
    public let fraction: Double
    /// The file 7-Zip is currently processing, when it says so.
    public let currentFile: String?

    public init(fraction: Double, currentFile: String?) {
        self.fraction = fraction
        self.currentFile = currentFile
    }
}

/// Result of an operation that finished (possibly with non-fatal warnings).
public struct OperationOutcome: Sendable {
    /// Non-empty when 7-Zip exited with code 1 (warning), e.g. a locked file was skipped.
    public let warnings: String?

    public init(warnings: String?) {
        self.warnings = warnings
    }
}
