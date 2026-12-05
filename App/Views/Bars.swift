import SevenZipKit
import SwiftUI

/// Clickable breadcrumb path: archive.7z › docs › images
struct PathBar: View {
    let model: ArchiveModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(model.breadcrumbs.enumerated()), id: \.offset) { index, crumb in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Button {
                        model.navigate(to: crumb.path)
                    } label: {
                        Label {
                            Text(crumb.name)
                        } icon: {
                            Image(systemName: index == 0 ? "archivebox" : "folder")
                        }
                        .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(index == model.breadcrumbs.count - 1 ? HierarchicalShapeStyle.primary : .secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }
}

struct StatusBar: View {
    let model: ArchiveModel

    var body: some View {
        HStack(spacing: 12) {
            Text(itemsText)
            Spacer()
            if let info = model.listing?.info {
                if let type = info.type { Text(type) }
                if info.isSolid { Text("Solid") }
                if model.listing?.hasEncryptedEntries == true {
                    Label("Encrypted", systemImage: "lock.fill")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private var itemsText: String {
        let count = model.rows.count
        let items = count == 1 ? "1 item" : "\(count) items"
        guard !model.selection.isEmpty else { return items }
        return "\(model.selection.count) of \(items) selected, \(Fmt.bytes(model.selectedSize))"
    }
}

struct InfoPopover: View {
    let model: ArchiveModel

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
            if let listing = model.listing {
                row("Format", listing.info.type ?? "Unknown")
                row("Method", listing.info.method ?? "—")
                row("Solid", listing.info.isSolid ? "Yes" : "No")
                row("Encrypted", listing.hasEncryptedEntries ? "Yes" : "No")
                if listing.info.isMultiVolume {
                    row("Volumes", listing.info.volumeCount.map(String.init) ?? "Yes")
                }
                Divider()
                row("Files", "\(listing.entries.filter { !$0.isDirectory }.count)")
                row("Folders", "\(listing.entries.filter(\.isDirectory).count)")
                row("Original size", Fmt.bytes(listing.totalSize))
                if let physical = listing.info.physicalSize {
                    row("Archive size", Fmt.bytes(physical))
                    if let ratio = Fmt.ratio(packed: physical, size: listing.totalSize) {
                        row("Ratio", ratio)
                    }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 260)
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }
}
