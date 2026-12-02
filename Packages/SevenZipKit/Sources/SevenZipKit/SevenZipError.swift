import Foundation

public enum SevenZipError: Error, Equatable, LocalizedError, Sendable {
    case executableNotFound
    case passwordRequired
    case wrongPassword
    case notAnArchive
    case invalidOptions(String)
    case cancelled
    case failed(exitCode: Int32, message: String)
    case parse(String)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound:
            return "The 7-Zip engine (7zz) could not be found."
        case .passwordRequired:
            return "This archive is encrypted. Enter its password to continue."
        case .wrongPassword:
            return "The password is incorrect."
        case .notAnArchive:
            return "This file is not an archive 7-Zip can open, or it is damaged."
        case .invalidOptions(let why):
            return why
        case .cancelled:
            return "The operation was cancelled."
        case .failed(let code, let message):
            return message.isEmpty ? "7-Zip failed (exit code \(code))." : message
        case .parse(let why):
            return "Could not read 7-Zip's output: \(why)"
        }
    }

    /// Maps a 7-Zip exit code plus its error text to an error, or nil on success.
    /// Exit codes: 0 OK, 1 warning, 2 fatal, 7 bad command line, 8 out of memory, 255 stopped.
    static func classify(exitCode: Int32, output: String, passwordProvided: Bool) -> SevenZipError? {
        if exitCode == 0 || exitCode == 1 { return nil }

        let lower = output.lowercased()
        let passwordHints = [
            "wrong password",
            "can not open encrypted archive",
            "cannot open encrypted archive",
            "data error in encrypted file",
        ]
        if passwordHints.contains(where: { lower.contains($0) }) {
            return passwordProvided ? .wrongPassword : .passwordRequired
        }
        if lower.contains("can not open the file as archive") || lower.contains("cannot open the file as archive") {
            return .notAnArchive
        }
        if exitCode == 255 { return .cancelled }

        let message = output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return .failed(exitCode: exitCode, message: message)
    }
}
