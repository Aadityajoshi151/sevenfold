import Foundation

/// Turns the `-bsp1` progress stream into `SevenZipProgress` values.
///
/// 7-Zip redraws one status line in place using backspaces, e.g.
/// "  45% 3 - docs/a.txt" followed by "\u{8}\u{8}..." and the next line.
/// Data can arrive split at any byte, so we buffer until a separator.
final class ProgressParser: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = Data()

    private static let separators: Set<UInt8> = [0x08, 0x0D, 0x0A] // \b \r \n

    func feed(_ data: Data) -> [SevenZipProgress] {
        lock.lock()
        defer { lock.unlock() }

        pending.append(data)
        guard let lastSep = pending.lastIndex(where: { Self.separators.contains($0) }) else {
            return []
        }

        let complete = pending[pending.startIndex...lastSep]
        pending = Data(pending[pending.index(after: lastSep)...])

        // Separators are ASCII, so splitting on them never breaks a UTF-8 sequence.
        return complete
            .split(whereSeparator: { Self.separators.contains($0) })
            .compactMap { String(data: Data($0), encoding: .utf8) }
            .compactMap { Self.parseSegment($0) }
    }

    static func parseSegment(_ segment: String) -> SevenZipProgress? {
        let text = segment.trimmingCharacters(in: .whitespaces)
        guard let pctIndex = text.firstIndex(of: "%"),
              let percent = Int(text[..<pctIndex]),
              (0...100).contains(percent)
        else { return nil }

        var rest = text[text.index(after: pctIndex)...].drop(while: { $0 == " " })
        // Optional file counter.
        rest = rest.drop(while: { $0.isNumber }).drop(while: { $0 == " " })
        // Optional operation marker: "- " extract, "+ " add, "T " test, "U " update, "D " delete...
        if let op = rest.first, "-+=UTDRA".contains(op), rest.dropFirst().first == " " {
            rest = rest.dropFirst(2)
        }
        let file = rest.isEmpty ? nil : String(rest)
        return SevenZipProgress(fraction: Double(percent) / 100, currentFile: file)
    }
}
