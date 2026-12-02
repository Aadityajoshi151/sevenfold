import Foundation

struct ProcessResult: Sendable {
    let exitCode: Int32
    let stdout: Data
    let stderr: Data

    var stdoutString: String { String(decoding: stdout, as: UTF8.self) }
    var stderrString: String { String(decoding: stderr, as: UTF8.self) }
}

/// Thread-safe byte buffer for collecting pipe output.
private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock(); data.append(chunk); lock.unlock()
    }

    var value: Data {
        lock.lock(); defer { lock.unlock() }
        return data
    }
}

enum ProcessRunner {
    /// Runs an executable, streaming stdout chunks to `onStdout`.
    /// Cancelling the calling Task terminates the process.
    static func run(
        executable: URL,
        arguments: [String],
        currentDirectory: URL? = nil,
        onStdout: (@Sendable (Data) -> Void)? = nil
    ) async throws -> ProcessResult {
        try Task.checkCancellation()

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        // Never let 7-Zip sit waiting for a typed answer or password.
        process.standardInput = FileHandle.nullDevice

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let outBuffer = LockedData()
        let errBuffer = LockedData()

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil; return }
            outBuffer.append(chunk)
            onStdout?(chunk)
        }
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil; return }
            errBuffer.append(chunk)
        }

        let result: ProcessResult = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { finished in
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    // Drain anything the handlers did not get to.
                    let restOut = outPipe.fileHandleForReading.readDataToEndOfFile()
                    if !restOut.isEmpty { outBuffer.append(restOut); onStdout?(restOut) }
                    errBuffer.append(errPipe.fileHandleForReading.readDataToEndOfFile())

                    continuation.resume(returning: ProcessResult(
                        exitCode: finished.terminationStatus,
                        stdout: outBuffer.value,
                        stderr: errBuffer.value
                    ))
                }
                do {
                    try process.run()
                } catch {
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }

        if Task.isCancelled { throw SevenZipError.cancelled }
        return result
    }
}
