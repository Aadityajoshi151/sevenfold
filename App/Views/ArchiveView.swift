import AppKit
import SevenZipKit
import SwiftUI

struct ArchiveView: View {
    @Bindable var model: ArchiveModel
    @State private var showInfo = false

    var body: some View {
        content
            .frame(minWidth: 640, minHeight: 360)
            .navigationTitle(model.url.lastPathComponent)
            .navigationSubtitle(model.currentFolder.isEmpty ? "" : "/" + model.currentFolder)
            .toolbar { toolbar }
            .searchable(text: $model.searchText, placement: .toolbar, prompt: "Search this folder")
            .sheet(item: $model.modal) { modal in
                ModalSheet(model: model, modal: modal)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView("Reading archive…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .locked:
            ContentUnavailableView {
                Label("Encrypted Archive", systemImage: "lock")
            } description: {
                Text("The file names in this archive are encrypted. Enter the password to see its contents.")
            } actions: {
                Button("Enter Password…") { model.promptForPassword() }
            }

        case .failed(let message):
            ContentUnavailableView {
                Label("Can't Open Archive", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { model.load() }
            }

        case .loaded:
            VStack(spacing: 0) {
                PathBar(model: model)
                Divider()
                FileTable(model: model)
                Divider()
                StatusBar(model: model)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                model.goUp()
            } label: {
                Label("Up", systemImage: "chevron.up")
            }
            .help("Go to the enclosing folder (⌘↑)")
            .keyboardShortcut(.upArrow, modifiers: .command)
            .disabled(!model.isLoaded || model.currentFolder.isEmpty)
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                model.showExtract(selectionOnly: !model.selection.isEmpty)
            } label: {
                Label("Extract", systemImage: "arrow.down.doc")
            }
            .help("Extract files from the archive (⌘E)")
            .keyboardShortcut("e")
            .disabled(!model.isLoaded || model.isBusy)

            Button {
                chooseFilesToAdd()
            } label: {
                Label("Add", systemImage: "plus.rectangle.on.folder")
            }
            .help(model.canModify ? "Add files to this folder of the archive" : "This kind of archive can't be changed")
            .disabled(!model.canModify || model.isBusy)

            Button {
                model.confirmDeleteSelection()
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .help("Delete the selected items from the archive (⌘⌫)")
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(!model.canModify || model.isBusy || model.selection.isEmpty)

            Button {
                model.testArchive()
            } label: {
                Label("Test", systemImage: "checkmark.shield")
            }
            .help("Check the archive for errors")
            .disabled(!model.isLoaded || model.isBusy)

            Button {
                showInfo.toggle()
            } label: {
                Label("Info", systemImage: "info.circle")
            }
            .help("Archive information (⌘I)")
            .keyboardShortcut("i")
            .disabled(!model.isLoaded)
            .popover(isPresented: $showInfo, arrowEdge: .bottom) {
                InfoPopover(model: model)
            }
        }
    }
}

extension ArchiveView {
    private func chooseFilesToAdd() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.message = model.currentFolder.isEmpty
            ? "Choose files and folders to add to the archive"
            : "Choose files and folders to add to “\(model.currentFolder)”"
        panel.prompt = "Add"
        if panel.runModal() == .OK {
            model.add(panel.urls)
        }
    }
}

/// Routes the current `Modal` to the right sheet.
private struct ModalSheet: View {
    let model: ArchiveModel
    let modal: Modal

    var body: some View {
        switch modal.kind {
        case .progress:
            ProgressSheet(model: model)
        case .password(let wrong):
            PasswordSheet(archiveName: model.url.lastPathComponent, wrong: wrong) { password in
                model.submitPassword(password)
            } onCancel: {
                model.cancelPassword()
            }
        case .extract(let selection):
            ExtractSheet(model: model, selectedPaths: selection)
        case .confirmDelete(let paths):
            DeleteSheet(count: paths.count, firstName: paths.first.map { ($0 as NSString).lastPathComponent }) {
                model.delete(paths)
            } onCancel: {
                model.modal = nil
            }
        case .message(let title, let text):
            MessageSheet(title: title, text: text) { model.modal = nil }
        }
    }
}
