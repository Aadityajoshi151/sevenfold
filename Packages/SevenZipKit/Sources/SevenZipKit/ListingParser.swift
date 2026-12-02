import Foundation

/// Parses the output of `7zz l -slt` (technical listing).
///
/// Shape of that output:
///
///     Listing archive: test.7z
///
///     --
///     Path = test.7z
///     Type = 7z
///     ...
///
///     ----------
///     Path = folder/a.txt
///     Size = 12
///     ...
///     (blank line between entries)
enum ListingParser {
    static func parse(_ output: String) throws -> ArchiveListing {
        enum Section { case preamble, archive, entries }

        var section = Section.preamble
        var archiveProps: [String: String] = [:]
        var entries: [ArchiveEntry] = []
        var block: [String: String] = [:]

        func flushBlock() {
            if let entry = makeEntry(from: block) { entries.append(entry) }
            block = [:]
        }

        // Swift treats "\r\n" as one Character, so normalise line endings first.
        let normalized = output.replacingOccurrences(of: "\r\n", with: "\n")
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : String(rawLine)

            switch section {
            case .preamble:
                if line == "--" { section = .archive }

            case .archive:
                if line.hasPrefix("----------") {
                    section = .entries
                } else if case let (key, value)? = keyValue(line), archiveProps[key] == nil {
                    archiveProps[key] = value
                }

            case .entries:
                if line.isEmpty {
                    flushBlock()
                } else if case let (key, value)? = keyValue(line) {
                    // A new "Path" while a block is open means a missing blank line; be lenient.
                    if key == "Path", block["Path"] != nil { flushBlock() }
                    block[key] = value
                }
            }
        }
        flushBlock()

        guard section != .preamble else {
            throw SevenZipError.parse("No archive section found in 7-Zip output")
        }
        return ArchiveListing(info: ArchiveInfo(properties: archiveProps), entries: entries)
    }

    static func keyValue(_ line: String) -> (String, String)? {
        if let range = line.range(of: " = ") {
            return (String(line[..<range.lowerBound]), String(line[range.upperBound...]))
        }
        if line.hasSuffix(" =") {
            return (String(line.dropLast(2)), "")
        }
        return nil
    }

    static func makeEntry(from block: [String: String]) -> ArchiveEntry? {
        guard let path = block["Path"], !path.isEmpty else { return nil }
        let attributes = block["Attributes"].flatMap { $0.isEmpty ? nil : $0 }
        return ArchiveEntry(
            path: path,
            isDirectory: isDirectory(folderFlag: block["Folder"], attributes: attributes),
            size: block["Size"].flatMap { UInt64($0) },
            packedSize: block["Packed Size"].flatMap { UInt64($0) },
            modified: block["Modified"].flatMap(parseDate),
            crc: block["CRC"].flatMap { $0.isEmpty ? nil : $0 },
            isEncrypted: block["Encrypted"] == "+",
            method: block["Method"].flatMap { $0.isEmpty ? nil : $0 },
            attributes: attributes
        )
    }

    /// 7-Zip reports folders either with "Folder = +" (zip, tar, ...) or with a
    /// "D" in the Windows attribute letters / a leading "d" in the unix mode (7z).
    static func isDirectory(folderFlag: String?, attributes: String?) -> Bool {
        if folderFlag == "+" { return true }
        if folderFlag == "-" { return false }
        guard let attributes else { return false }
        let tokens = attributes.split(separator: " ")
        if let windows = tokens.first, windows.contains("D") { return true }
        if tokens.count > 1, tokens[1].hasPrefix("d") { return true }
        return false
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current // 7-Zip prints local time
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    /// Accepts "2024-05-01 10:20:30" and "2024-05-01 10:20:30.1234567".
    static func parseDate(_ value: String) -> Date? {
        guard value.count >= 19 else { return nil }
        return dateFormatter.date(from: String(value.prefix(19)))
    }
}
