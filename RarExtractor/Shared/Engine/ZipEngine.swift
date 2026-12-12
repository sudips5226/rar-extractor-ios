import Foundation
import ZIPFoundation

/// ZIP (and .cbz comics) via ZIPFoundation. Streams, so large files are fine.
/// Note: ZIPFoundation can't decrypt password-protected ZIPs.
enum ZipEngine {

    private static func openArchive(_ source: ArchiveSource) throws -> ZIPFoundation.Archive {
        do {
            return try ZIPFoundation.Archive(url: source.mainURL, accessMode: .read)
        } catch {
            throw ArchiveError.unreadable("It may be damaged or not a ZIP file.")
        }
    }

    static func open(_ source: ArchiveSource) throws -> ArchiveSummary {
        let archive = try openArchive(source)
        var items: [ArchiveItem] = []
        for entry in archive where entry.type != .symlink {
            guard let path = PathSanitizer.safeRelativePath(entry.path) else { continue }
            items.append(ArchiveItem(
                id: entry.path,
                path: path,
                size: entry.type == .directory ? 0 : entry.uncompressedSize,
                isDirectory: entry.type == .directory,
                isEncrypted: false,
                modified: entry.fileAttributes[.modificationDate] as? Date
            ))
        }

        // ZIPFoundation silently hides encrypted entries. An "empty" ZIP that
        // isn't tiny is almost certainly password protected.
        if items.isEmpty, source.mainURL.fileSize > 1024 {
            throw ArchiveError.unsupported("This ZIP appears to be password protected. Password-protected ZIPs aren't supported yet.")
        }

        return ArchiveSummary(format: .zip, items: items, comment: nil,
                              isMultiVolume: false, missingParts: false, needsPassword: false)
    }

    static func extract(_ source: ArchiveSource, ids: Set<String>?, writer: ExtractionWriter) throws {
        let archive = try openArchive(source)
        for entry in archive where ids?.contains(entry.path) ?? true {
            try writer.throwIfCancelled()
            switch entry.type {
            case .directory:
                try writer.makeDirectory(entry.path)
            case .symlink:
                continue
            case .file:
                try writer.beginFile(entry.path)
                do {
                    _ = try archive.extract(entry, skipCRC32: false) { data in
                        guard writer.write(data) else { throw ArchiveError.cancelled }
                    }
                    try writer.endFile(modified: entry.fileAttributes[.modificationDate] as? Date)
                } catch {
                    writer.abortFile()
                    if let writeError = writer.writeError { throw writeError }
                    if writer.cancelled { throw ArchiveError.cancelled }
                    if let archiveError = error as? ArchiveError { throw archiveError }
                    throw ArchiveError.unreadable("\(entry.path) is damaged.")
                }
            }
        }
    }

    static func data(_ source: ArchiveSource, id: String) throws -> Data {
        let archive = try openArchive(source)
        guard let entry = archive[id] else { throw ArchiveError.unreadable("File not found in archive.") }
        var result = Data()
        _ = try archive.extract(entry) { result.append($0) }
        return result
    }
}
