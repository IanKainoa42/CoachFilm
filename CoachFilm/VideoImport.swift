import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct VideoTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let copy = VideoImport.tempURL(extension: received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return VideoTransferable(url: copy)
        }
    }
}

enum VideoImport {
    static func tempURL(extension ext: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("import-\(UUID().uuidString).\(ext)")
    }

    /// Copies a security-scoped file (e.g. from `.fileImporter`) into temp so playback
    /// doesn't depend on the scope staying alive.
    static func copyToTemp(_ source: URL) throws -> URL {
        let needsScope = source.startAccessingSecurityScopedResource()
        defer { if needsScope { source.stopAccessingSecurityScopedResource() } }

        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
        let dest = tempURL(extension: ext)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: source, to: dest)
        return dest
    }
}
