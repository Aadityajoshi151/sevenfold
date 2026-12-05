import CoreTransferable
import SevenZipKit
import UniformTypeIdentifiers

/// A file or folder dragged out of the archive table. Nothing is extracted
/// until it is dropped; then it is extracted to a temporary folder and the
/// drop target (e.g. Finder) receives a copy.
struct ArchiveDragItem: Transferable, Sendable {
    let executable: URL
    let archive: URL
    let password: String?
    /// What 7-Zip should extract (implicit folders already expanded).
    let paths: [String]
    /// Path of the dragged item inside the archive.
    let relativePath: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .item) { item in
            SentTransferredFile(try await item.extract())
        }
    }

    private func extract() async throws -> URL {
        let folder = TempFiles.newFolder()
        try await SevenZip(executable: executable).extract(
            archive: archive,
            to: folder,
            entries: paths,
            password: password,
            overwrite: .overwrite
        )
        return folder.appendingPathComponent(relativePath)
    }
}
