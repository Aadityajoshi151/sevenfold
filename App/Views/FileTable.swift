import SevenZipKit
import SwiftUI

struct FileTable: View {
    @Bindable var model: ArchiveModel

    var body: some View {
        Table(of: Row.self, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("Name", value: \.displayName, comparator: String.StandardComparator.localizedStandard) { row in
                HStack(spacing: 6) {
                    Image(nsImage: FileIcons.icon(for: row.entry))
                        .resizable()
                        .frame(width: 16, height: 16)
                    Text(row.displayName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .help(row.entry.path)
            }
            .width(min: 180, ideal: 320)

            TableColumn("Size", value: \.size) { row in
                Text(Fmt.bytes(row.size))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)

            TableColumn("Packed", value: \.packed) { row in
                Text(row.entry.isDirectory || row.entry.packedSize == nil ? "" : Fmt.bytes(row.packed))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)

            TableColumn("Modified", value: \.modified) { row in
                Text(row.entry.modified.map(Fmt.date) ?? "")
                    .foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 140)

            TableColumn("CRC", value: \.crc) { row in
                Text(row.crc)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)

            TableColumn("", value: \.encryptedKey) { row in
                if row.entry.isEncrypted {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                        .help("Encrypted")
                        .accessibilityLabel("Encrypted")
                }
            }
            .width(18)
        } rows: {
            ForEach(model.rows) { row in
                // Drag rows out to Finder; extraction happens on drop.
                TableRow(row)
                    .draggable(model.dragItem(for: row))
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if !ids.isEmpty {
                Button("Open") { model.openItems(ids) }
                Button("Extract…") {
                    model.selection = ids
                    model.showExtract(selectionOnly: true)
                }
            }
        } primaryAction: { ids in
            model.openItems(ids)
        }
        // Drop files from Finder to add them to the current folder.
        .dropDestination(for: URL.self) { urls, _ in
            guard model.canModify, !model.isBusy else { return false }
            model.add(urls)
            return true
        }
        .overlay {
            if model.rows.isEmpty {
                Text(model.searchText.isEmpty ? "This folder is empty" : "No matches")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
