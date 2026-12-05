import AppKit
import Observation
import SevenZipKit
import SwiftUI

/// Finder right-click actions (macOS Services), declared under NSServices in
/// project.yml. Each NSMessage name below matches a method here.
@MainActor
final class QuickActions: NSObject {
    static let shared = QuickActions()

    enum Kind {
        case extractHere, extractToFolder, test

        func title(count: Int) -> String {
            let what = count == 1 ? "archive" : "\(count) archives"
            switch self {
            case .extractHere, .extractToFolder: return "Extracting \(what)"
            case .test: return "Testing \(what)"
            }
        }
    }

    // MARK: - Service entry points

    @objc func compressFiles(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = fileURLs(from: pboard)
        guard !urls.isEmpty else { return }
        NSApp.activate()
        let groups = Dictionary(grouping: urls) { $0.deletingLastPathComponent().standardizedFileURL }
        groups.values.forEach { WindowManager.shared.showCompress($0) }
    }

    @objc func extractHere(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        run(.extractHere, on: fileURLs(from: pboard))
    }

    @objc func extractToFolder(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        run(.extractToFolder, on: fileURLs(from: pboard))
    }

    @objc func testArchive(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        run(.test, on: fileURLs(from: pboard))
    }

    @objc func openArchive(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        NSApp.activate()
        fileURLs(from: pboard).forEach { WindowManager.shared.open($0) }
    }

    // MARK: - Batch runner

    func run(_ kind: Kind, on urls: [URL]) {
        let archives = urls.filter { ArchiveNaming.isArchive($0) && !ArchiveNaming.isFollowUpVolume($0) }
        guard !archives.isEmpty else {
            NSSound.beep()
            return
        }

        NSApp.activate()
        let job = BatchJob(title: kind.title(count: archives.count))
        let window = WindowManager.shared.showPanel(title: "Sevenfold", size: NSSize(width: 420, height: 150)) {
            BatchJobView(job: job)
        }

        job.task = Task {
            defer { window.close() }
            guard let engine = try? SevenZip() else {
                showAlert("The 7-Zip engine (7zz) was not found.", details: nil)
                return
            }

            var failures: [String] = []
            var extracted: [URL] = []
            var passed = 0

            for (index, archive) in archives.enumerated() {
                job.detail = archive.lastPathComponent
                job.step = archives.count > 1 ? "\(index + 1) of \(archives.count)" : nil
                job.progress = 0
                var password: String?

                attempt: while true {
                    do {
                        let progress: ProgressHandler = { update in
                            Task { @MainActor in job.progress = update.fraction }
                        }
                        switch kind {
                        case .test:
                            try await engine.test(archive: archive, password: password, progress: progress)
                            passed += 1
                        case .extractHere, .extractToFolder:
                            let target = try await destination(for: archive, kind: kind, engine: engine, password: password)
                            try await engine.extract(
                                archive: archive,
                                to: target.folder,
                                password: password,
                                overwrite: .renameExtracted,
                                progress: progress
                            )
                            extracted.append(target.reveal)
                        }
                        break attempt
                    } catch let error as SevenZipError where error == .passwordRequired || error == .wrongPassword {
                        guard let entered = askPassword(for: archive, wrong: error == .wrongPassword) else {
                            failures.append("\(archive.lastPathComponent): skipped (no password)")
                            break attempt
                        }
                        password = entered
                    } catch let error where error is CancellationError || (error as? SevenZipError) == .cancelled {
                        return
                    } catch {
                        failures.append("\(archive.lastPathComponent): \(error.localizedDescription)")
                        break attempt
                    }
                }
            }

            window.close()
            if !extracted.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(extracted)
            }
            if !failures.isEmpty {
                showAlert("Some archives had problems", details: failures.joined(separator: "\n"))
            } else if kind == .test {
                showAlert(
                    passed == 1 ? "No errors found" : "No errors found in \(passed) archives",
                    details: "Every file passed its integrity check."
                )
            }
        }
    }

    /// "Extract Here" works like Finder's Archive Utility: an archive holding a
    /// single top-level item is extracted next to the archive; anything else
    /// goes into a new folder named after it, so files never spill everywhere.
    private func destination(
        for archive: URL,
        kind: Kind,
        engine: SevenZip,
        password: String?
    ) async throws -> (folder: URL, reveal: URL) {
        let parent = archive.deletingLastPathComponent()
        let base = ArchiveNaming.baseName(of: archive)

        if kind == .extractHere {
            let listing = try await engine.list(archive: archive, password: password)
            let topLevel = Set(listing.entries.compactMap { $0.path.split(separator: "/").first.map(String.init) })
            if topLevel.count == 1, let only = topLevel.first,
               !FileManager.default.fileExists(atPath: parent.appendingPathComponent(only).path) {
                return (parent, parent.appendingPathComponent(only))
            }
        }

        let folder = uniqueFolder(in: parent, named: base)
        return (folder, folder)
    }

    // MARK: - Helpers

    private func fileURLs(from pboard: NSPasteboard) -> [URL] {
        let objects = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (objects as? [URL]) ?? []
    }

    private func uniqueFolder(in parent: URL, named name: String) -> URL {
        var candidate = parent.appendingPathComponent(name, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(name) \(n)", isDirectory: true)
            n += 1
        }
        return candidate
    }

    private func askPassword(for archive: URL, wrong: Bool) -> String? {
        let alert = NSAlert()
        alert.messageText = wrong
            ? "Wrong password for “\(archive.lastPathComponent)”"
            : "“\(archive.lastPathComponent)” is encrypted"
        alert.informativeText = "Enter the password to continue."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Skip")
        alert.window.initialFirstResponder = field
        NSApp.activate()

        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return nil }
        return field.stringValue
    }

    private func showAlert(_ title: String, details: String?) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = details ?? ""
        NSApp.activate()
        alert.runModal()
    }
}

// MARK: - Progress window

@MainActor
@Observable
final class BatchJob {
    let title: String
    var detail: String = ""
    var step: String?
    var progress: Double = 0
    @ObservationIgnored var task: Task<Void, Never>?

    init(title: String) {
        self.title = title
    }
}

struct BatchJobView: View {
    let job: BatchJob

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(job.title).font(.headline)
                Spacer()
                if let step = job.step {
                    Text(step).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            ProgressView(value: job.progress)
            Text(job.detail)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { job.task?.cancel() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
