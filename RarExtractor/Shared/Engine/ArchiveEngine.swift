import Foundation

/// One entry point for every format. All of this is slow, blocking work:
/// call it off the main thread.
enum ArchiveEngine {

    static func open(_ source: ArchiveSource, password: String?) throws -> ArchiveSummary {
        switch source.format {
        case .rar: return try RarEngine.open(source, password: password)
        case .zip: return try ZipEngine.open(source, password: password)
        default:
            #if NO_LIBARCHIVE
            guard CompressedEngine.canHandle(source.format) else {
                throw ArchiveError.unsupported("\(source.format.displayName) files aren't supported in this version.")
            }
            var summary = try CompressedEngine.open(source)
            summary.usesFallbackEngine = true
            return summary
            #else
            do {
                return try LibArchiveEngine.open(source)
            } catch ArchiveError.unreadable(let message) {
                // Rare variants libarchive can't read: try the older in-memory engine.
                guard CompressedEngine.canHandle(source.format),
                      var summary = try? CompressedEngine.open(source) else {
                    throw ArchiveError.unreadable(message)
                }
                summary.usesFallbackEngine = true
                return summary
            }
            #endif
        }
    }

    /// Extracts `ids` (raw entry names, or nil for everything) into `destination`.
    static func extract(
        _ source: ArchiveSource,
        password: String?,
        ids: Set<String>?,
        summary: ArchiveSummary,
        to destination: URL,
        progress: @escaping @Sendable (Double, String) -> Void,
        isCancelled: @escaping @Sendable () -> Bool,
        conflict: ConflictPolicy = .replace
    ) throws {
        let selected = summary.files.filter { ids?.contains($0.id) ?? true }
        let total = selected.reduce(UInt64(0)) { $0 + ($1.size ?? 0) }
        let writer = try ExtractionWriter(
            destination: destination,
            totalBytes: total,
            progress: progress,
            isCancelled: isCancelled,
            conflict: conflict
        )
        switch source.format {
        case .rar: try RarEngine.extract(source, password: password, ids: ids, writer: writer)
        case .zip: try ZipEngine.extract(source, password: password, ids: ids, writer: writer)
        default:
            #if NO_LIBARCHIVE
            try CompressedEngine.extract(source, ids: ids, writer: writer)
            #else
            if summary.usesFallbackEngine {
                try CompressedEngine.extract(source, ids: ids, writer: writer)
            } else {
                try LibArchiveEngine.extract(source, ids: ids, writer: writer)
            }
            #endif
        }
        writer.finish()
    }

    /// Decodes everything without saving, so damaged files show up (CRC errors).
    static func test(
        _ source: ArchiveSource,
        password: String?,
        summary: ArchiveSummary,
        progress: @escaping @Sendable (Double, String) -> Void,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws {
        let total = summary.files.reduce(UInt64(0)) { $0 + ($1.size ?? 0) }
        let writer = try ExtractionWriter(
            destination: FileManager.default.temporaryDirectory,
            totalBytes: total,
            progress: progress,
            isCancelled: isCancelled,
            testOnly: true
        )
        switch source.format {
        case .rar: try RarEngine.extract(source, password: password, ids: nil, writer: writer)
        case .zip: try ZipEngine.extract(source, password: password, ids: nil, writer: writer)
        default:
            #if NO_LIBARCHIVE
            try CompressedEngine.extract(source, ids: nil, writer: writer)
            #else
            if summary.usesFallbackEngine {
                try CompressedEngine.extract(source, ids: nil, writer: writer)
            } else {
                try LibArchiveEngine.extract(source, ids: nil, writer: writer)
            }
            #endif
        }
        writer.finish()
    }

    /// Reads a single file into memory (previews and comic pages).
    static func data(_ source: ArchiveSource, password: String?, id: String) throws -> Data {
        switch source.format {
        case .rar: return try RarEngine.data(source, password: password, id: id)
        case .zip: return try ZipEngine.data(source, password: password, id: id)
        default:
            #if NO_LIBARCHIVE
            return try CompressedEngine.data(source, id: id)
            #else
            do {
                return try LibArchiveEngine.data(source, id: id)
            } catch ArchiveError.unreadable(let message) {
                guard CompressedEngine.canHandle(source.format),
                      let data = try? CompressedEngine.data(source, id: id) else {
                    throw ArchiveError.unreadable(message)
                }
                return data
            }
            #endif
        }
    }

    /// Extracts one file into a temporary folder and returns its URL (for Quick Look).
    /// Streams to disk, so even a big video doesn't have to fit in memory.
    static func previewFile(
        _ source: ArchiveSource,
        password: String?,
        item: ArchiveItem,
        summary: ArchiveSummary,
        isCancelled: @escaping @Sendable () -> Bool = { false }
    ) throws -> URL {
        let folder = try ExtractionStore.newPreviewFolder()
        try extract(source, password: password, ids: [item.id], summary: summary, to: folder,
                    progress: { _, _ in }, isCancelled: isCancelled)
        return folder.appendingPathComponent(item.path)
    }
}
