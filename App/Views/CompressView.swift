import AppKit
import SevenZipKit
import SwiftUI

struct CompressView: View {
    @Bindable var model: CompressModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: model.items.first?.path ?? "/"))
                            .resizable()
                            .frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.summary).lineLimit(1).truncationMode(.middle)
                            if model.items.count > 1 {
                                Text(model.items.map(\.lastPathComponent).joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                }

                Section("Archive") {
                    LabeledContent("Name") {
                        HStack(spacing: 4) {
                            TextField("Name", text: $model.name)
                                .labelsHidden()
                            Text("." + model.format.fileExtension)
                                .foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Save in") {
                        HStack {
                            Text(model.folder.path(percentEncoded: false))
                                .lineLimit(1)
                                .truncationMode(.head)
                                .help(model.folder.path(percentEncoded: false))
                            Spacer()
                            Button("Choose…") { model.chooseFolder() }
                        }
                    }
                    Picker("Format", selection: $model.format) {
                        ForEach(ArchiveFormat.allCases) { format in
                            Text(format.displayName)
                                .tag(format)
                                .selectionDisabled(!model.isAllowed(format))
                        }
                    }
                    Picker("Compression", selection: $model.level) {
                        ForEach(CompressionLevel.allCases) { level in
                            Text(level.displayName).tag(level)
                        }
                    }
                    .disabled(!model.format.supportsCompressionLevel)
                }

                Section {
                    SecureField("Password", text: $model.password)
                    SecureField("Confirm password", text: $model.confirmPassword)
                    Toggle("Encrypt file names", isOn: $model.encryptFileNames)
                        .disabled(!model.format.supportsEncryptedFileNames || model.password.isEmpty)
                        .help("Without the password, nobody can even see what's inside (7z only)")
                } header: {
                    Text("Password")
                } footer: {
                    if !model.format.supportsPassword {
                        Text("\(model.format.displayName) archives can't be password-protected. Choose 7z or ZIP.")
                            .foregroundStyle(.secondary)
                    } else if model.format == .zip, !model.password.isEmpty {
                        Text("ZIP uses AES-256. Older unzip tools may not open it.")
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!model.format.supportsPassword)

                Section("Options") {
                    Picker("Split into parts", selection: $model.split) {
                        ForEach(CompressModel.SplitSize.allCases) { size in
                            Text(size.displayName).tag(size)
                        }
                    }
                    if model.split == .custom {
                        LabeledContent("Part size") {
                            HStack(spacing: 4) {
                                TextField("MB", value: $model.customSplitMB, format: .number)
                                    .labelsHidden()
                                    .frame(width: 90)
                                Text("MB").foregroundStyle(.secondary)
                            }
                        }
                    }
                    Toggle("Show in Finder when done", isOn: $model.revealWhenDone)
                }
            }
            .formStyle(.grouped)
            .disabled(model.isRunning)

            footer
                .padding([.horizontal, .bottom], 20)
                .padding(.top, 4)
        }
        .frame(width: 520)
        .onDisappear { model.cancel() }
    }

    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.isRunning {
                ProgressView(value: model.progress)
                Text(model.currentFile ?? "Starting…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            } else if let problem = model.problem {
                Text(problem).foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                if model.isRunning {
                    Button("Cancel", role: .cancel) { model.cancel() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button("Cancel", role: .cancel, action: close)
                        .keyboardShortcut(.cancelAction)
                    Button("Compress") { model.compress() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.problem != nil)
                }
            }
        }
    }
}
