import AppKit
import SevenZipKit
import SwiftUI

// MARK: - Extract

struct ExtractSheet: View {
    let model: ArchiveModel
    /// Paths selected in the table; empty means the whole archive.
    let selectedPaths: [String]

    enum Scope: Hashable { case all, selected }

    @State private var parentFolder: URL
    @State private var scope: Scope

    @AppStorage("extract.intoSubfolder") private var intoSubfolder = true
    @AppStorage("extract.overwrite") private var overwrite: OverwriteMode = .renameExtracted
    @AppStorage("extract.keepFolders") private var keepFolders = true
    @AppStorage("extract.reveal") private var revealWhenDone = true

    init(model: ArchiveModel, selectedPaths: [String]) {
        self.model = model
        self.selectedPaths = selectedPaths
        _parentFolder = State(initialValue: model.url.deletingLastPathComponent())
        _scope = State(initialValue: selectedPaths.isEmpty ? .all : .selected)
    }

    private var subfolderName: String { ArchiveNaming.baseName(of: model.url) }

    private var destination: URL {
        intoSubfolder
            ? parentFolder.appendingPathComponent(subfolderName, isDirectory: true)
            : parentFolder
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                LabeledContent("Extract to") {
                    HStack {
                        Text(destination.path(percentEncoded: false))
                            .lineLimit(1)
                            .truncationMode(.head)
                            .help(destination.path(percentEncoded: false))
                        Spacer()
                        Button("Choose…", action: chooseFolder)
                    }
                }
                Toggle("Create folder “\(subfolderName)”", isOn: $intoSubfolder)

                Picker("Files", selection: $scope) {
                    Text("Whole archive").tag(Scope.all)
                    Text("Selected items (\(selectedPaths.count))").tag(Scope.selected)
                }
                .pickerStyle(.radioGroup)
                .disabled(selectedPaths.isEmpty)

                Picker("If a file already exists", selection: $overwrite) {
                    ForEach(OverwriteMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Toggle("Keep folder structure", isOn: $keepFolders)
                Toggle("Show in Finder when done", isOn: $revealWhenDone)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.modal = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Extract", action: extract)
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 520)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = parentFolder
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            parentFolder = url
        }
    }

    private func extract() {
        model.modal = nil
        model.extract(
            entries: scope == .selected ? selectedPaths : nil,
            to: destination,
            overwrite: overwrite,
            keepFolders: keepFolders,
            revealWhenDone: revealWhenDone
        )
    }
}

// MARK: - Password

struct PasswordSheet: View {
    let archiveName: String
    let wrong: Bool
    let onSubmit: (String) -> Void
    let onCancel: () -> Void

    @State private var password = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Enter Password").font(.headline)
                    Text("“\(archiveName)” is protected with a password.")
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "lock.fill")
                    .font(.title)
                    .foregroundStyle(.secondary)
            }

            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(submit)

            if wrong {
                Label("That password is incorrect. Try again.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("OK", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear { focused = true }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        onSubmit(password)
    }
}

// MARK: - Progress

struct ProgressSheet: View {
    let model: ArchiveModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.jobTitle).font(.headline)
            ProgressView(value: model.progress)
            Text(model.progressFile ?? " ")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack {
                Text(model.progress.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { model.cancelJob() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .interactiveDismissDisabled()
    }
}

// MARK: - Delete

struct DeleteSheet: View {
    let count: Int
    let firstName: String?
    let onDelete: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text("They will be removed from the archive. This can't be undone.")
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "trash")
                    .font(.title)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Delete", role: .destructive, action: onDelete)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    private var title: String {
        if count == 1, let firstName { return "Delete “\(firstName)” from the archive?" }
        return "Delete \(count) items from the archive?"
    }
}

// MARK: - Message

struct MessageSheet: View {
    let title: String
    let text: String
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            ScrollView {
                Text(text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 200)
            HStack {
                Spacer()
                Button("OK", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}
