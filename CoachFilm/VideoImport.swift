import CoreTransferable
import Foundation
import UniformTypeIdentifiers

enum VideoImportError: LocalizedError {
    case fileTooLarge(actualBytes: Int64, maxBytes: Int64)
    case fileSizeUnavailable

    var errorDescription: String? {
        switch self {
        case .fileTooLarge(let actualBytes, let maxBytes):
            let actual = ByteCountFormatter.string(fromByteCount: actualBytes, countStyle: .file)
            let max = ByteCountFormatter.string(fromByteCount: maxBytes, countStyle: .file)
            return "That video is \(actual). Import videos must be \(max) or smaller."
        case .fileSizeUnavailable:
            return "Couldn't verify the video size before importing."
        }
    }
}

struct VideoImportPolicy {
    static let production = VideoImportPolicy()

    var maxFileBytes: Int64 = 2 * 1024 * 1024 * 1024
    var removesPriorImports: Bool = true
}

struct VideoTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let copy = try VideoImport.copySelectedVideo(
                received.file,
                fallbackExtension: "mov"
            )
            return VideoTransferable(url: copy)
        }
    }
}

enum VideoImport {
    private static let importPrefix = "import-"

    static func tempURL(extension ext: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("\(importPrefix)\(UUID().uuidString)")
            .appendingPathExtension(sanitizedExtension(ext, fallback: "mov"))
    }

    /// Copies a security-scoped file (e.g. from `.fileImporter`) into temp so playback
    /// doesn't depend on the scope staying alive.
    static func copyToTemp(
        _ source: URL,
        policy: VideoImportPolicy = .production
    ) throws -> URL {
        let needsScope = source.startAccessingSecurityScopedResource()
        defer { if needsScope { source.stopAccessingSecurityScopedResource() } }

        return try copySelectedVideo(
            source,
            fallbackExtension: "mov",
            policy: policy
        )
    }

    static func copySelectedVideo(
        _ source: URL,
        fallbackExtension: String,
        policy: VideoImportPolicy = .production
    ) throws -> URL {
        let bytes = try fileSizeBytes(for: source)
        guard bytes <= policy.maxFileBytes else {
            throw VideoImportError.fileTooLarge(
                actualBytes: bytes,
                maxBytes: policy.maxFileBytes
            )
        }

        let ext = source.pathExtension.isEmpty ? fallbackExtension : source.pathExtension
        let dest = tempURL(extension: ext)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: source, to: dest)

        if policy.removesPriorImports {
            purgeTemporaryImports(keeping: dest)
        }

        return dest
    }

    private static func fileSizeBytes(for source: URL) throws -> Int64 {
        let values = try source.resourceValues(forKeys: [.fileSizeKey])
        if let fileSize = values.fileSize {
            return Int64(fileSize)
        }

        let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
        if let fileSize = attributes[.size] as? NSNumber {
            return fileSize.int64Value
        }

        throw VideoImportError.fileSizeUnavailable
    }

    private static func purgeTemporaryImports(keeping keptURL: URL) {
        let fileManager = FileManager.default
        let tempDirectory = fileManager.temporaryDirectory
        guard let urls = try? fileManager.contentsOfDirectory(
            at: tempDirectory,
            includingPropertiesForKeys: nil
        ) else { return }

        let kept = keptURL.standardizedFileURL
        for url in urls where url.lastPathComponent.hasPrefix(importPrefix) {
            guard url.standardizedFileURL != kept else { continue }
            try? fileManager.removeItem(at: url)
        }
    }

    private static func sanitizedExtension(_ ext: String, fallback: String) -> String {
        let clean = ext.lowercased().filter { $0.isLetter || $0.isNumber }
        return clean.isEmpty ? fallback : String(clean.prefix(8))
    }
}
