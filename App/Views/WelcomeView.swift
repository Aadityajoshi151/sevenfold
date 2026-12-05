import AppKit
import SevenZipKit
import SwiftUI
import UniformTypeIdentifiers

struct WelcomeView: View {
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "archivebox")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.secondary)

            Text("Sevenfold")
                .font(.title.bold())

            Text("Drop an archive here to open it,\nor drop files and folders to compress them.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack {
                Button("New Archive…") { WindowManager.shared.showNewArchivePanel() }
                Button("Open Archive…") { WindowManager.shared.showOpenPanel() }
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.3))
                .padding(12)
        }
        .dropDestination(for: URL.self) { urls, _ in
            WindowManager.shared.route(urls)
            return !urls.isEmpty
        } isTargeted: {
            isTargeted = $0
        }
    }
}

struct SettingsView: View {
    @State private var enginePath = "Looking…"
    @State private var engineVersion = ""

    var body: some View {
        Form {
            Section("Engine") {
                LabeledContent("7-Zip") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(engineVersion.isEmpty ? "—" : engineVersion)
                        Text(enginePath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            DefaultAppsSection()
            Section("Finder") {
                Text("Right-click files in Finder and look under Quick Actions or Services for “Compress with Sevenfold”, “Extract Here” and more. If they don't appear, turn them on in System Settings → Keyboard → Keyboard Shortcuts → Services → Files and Folders.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 560)
        .task {
            guard let url = SevenZipLocator.locate() else {
                enginePath = "Not found"
                return
            }
            enginePath = url.path(percentEncoded: false)
            engineVersion = (try? await SevenZip(executable: url).version()) ?? ""
        }
    }
}

/// Lets you make Sevenfold the app that opens each archive type on double-click.
private struct DefaultAppsSection: View {
    struct Kind: Identifiable {
        let id: String // file extension
        let type: UTType
    }

    private static let kinds: [Kind] = [
        ("7z", "org.7-zip.7-zip-archive"),
        ("zip", "public.zip-archive"),
        ("rar", "com.rarlab.rar-archive"),
        ("tar", "public.tar-archive"),
        ("gz", "org.gnu.gnu-zip-archive"),
        ("bz2", "public.bzip2-archive"),
        ("xz", "org.tukaani.xz-archive"),
        ("iso", "public.iso-image"),
    ].compactMap { ext, identifier in
        UTType(identifier).map { Kind(id: ext, type: $0) }
    }

    @State private var handlers: [String: URL] = [:]
    @State private var error: String?

    private var myself: URL { Bundle.main.bundleURL.standardizedFileURL }

    var body: some View {
        Section {
            ForEach(Self.kinds) { kind in
                LabeledContent(".\(kind.id)") {
                    HStack {
                        let handler = handlers[kind.id]
                        Text(handler.map { FileManager.default.displayName(atPath: $0.path) } ?? "None")
                            .foregroundStyle(.secondary)
                        if handler?.standardizedFileURL == myself {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .accessibilityLabel("Sevenfold is the default")
                        } else {
                            Button("Use Sevenfold") { Task { await makeDefault([kind]) } }
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Use Sevenfold for All") { Task { await makeDefault(Self.kinds) } }
            }
            if let error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
        } header: {
            Text("Default App")
        } footer: {
            Text("macOS may ask you to confirm each change.")
                .foregroundStyle(.secondary)
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        var result: [String: URL] = [:]
        for kind in Self.kinds {
            result[kind.id] = NSWorkspace.shared.urlForApplication(toOpen: kind.type)
        }
        handlers = result
    }

    private func makeDefault(_ kinds: [Kind]) async {
        error = nil
        for kind in kinds {
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: myself, toOpen: kind.type)
            } catch {
                self.error = "Couldn't change .\(kind.id): \(error.localizedDescription)"
            }
        }
        refresh()
    }
}
