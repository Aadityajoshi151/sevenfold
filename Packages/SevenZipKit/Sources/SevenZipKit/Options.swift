import Foundation

public enum ArchiveFormat: String, CaseIterable, Identifiable, Sendable {
    case sevenZip = "7z"
    case zip
    case tar
    case gzip
    case bzip2
    case xz

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "ZIP"
        case .tar: return "TAR"
        case .gzip: return "GZip"
        case .bzip2: return "BZip2"
        case .xz: return "XZ"
        }
    }

    public var fileExtension: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "zip"
        case .tar: return "tar"
        case .gzip: return "gz"
        case .bzip2: return "bz2"
        case .xz: return "xz"
        }
    }

    /// Value for 7-Zip's `-t` switch.
    var typeSwitch: String { rawValue }

    public var supportsPassword: Bool { self == .sevenZip || self == .zip }
    public var supportsEncryptedFileNames: Bool { self == .sevenZip }
    public var supportsCompressionLevel: Bool { self != .tar }
    /// gzip, bzip2 and xz compress a single file only.
    public var isSingleFileOnly: Bool { self == .gzip || self == .bzip2 || self == .xz }
}

public enum CompressionLevel: Int, CaseIterable, Identifiable, Sendable {
    case store = 0
    case fastest = 1
    case fast = 3
    case normal = 5
    case maximum = 7
    case ultra = 9

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .store: return "Store (no compression)"
        case .fastest: return "Fastest"
        case .fast: return "Fast"
        case .normal: return "Normal"
        case .maximum: return "Maximum"
        case .ultra: return "Ultra"
        }
    }
}

/// What to do when an extracted file already exists.
public enum OverwriteMode: String, CaseIterable, Identifiable, Sendable {
    case overwrite
    case skip
    case renameExtracted
    case renameExisting

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .overwrite: return "Replace existing files"
        case .skip: return "Skip existing files"
        case .renameExtracted: return "Keep both (rename extracted)"
        case .renameExisting: return "Keep both (rename existing)"
        }
    }

    var switchValue: String {
        switch self {
        case .overwrite: return "-aoa"
        case .skip: return "-aos"
        case .renameExtracted: return "-aou"
        case .renameExisting: return "-aot"
        }
    }
}

public struct CompressionOptions: Sendable {
    public var format: ArchiveFormat
    public var level: CompressionLevel
    /// nil or empty means no encryption.
    public var password: String?
    /// 7z only: hide file names until the password is entered.
    public var encryptFileNames: Bool
    /// Split into volumes of this many bytes. nil means one file.
    public var volumeSize: UInt64?
    /// Leave out .DS_Store, __MACOSX and AppleDouble "._" files.
    public var excludeMacJunk: Bool

    public init(
        format: ArchiveFormat = .sevenZip,
        level: CompressionLevel = .normal,
        password: String? = nil,
        encryptFileNames: Bool = false,
        volumeSize: UInt64? = nil,
        excludeMacJunk: Bool = true
    ) {
        self.format = format
        self.level = level
        self.password = password
        self.encryptFileNames = encryptFileNames
        self.volumeSize = volumeSize
        self.excludeMacJunk = excludeMacJunk
    }
}
