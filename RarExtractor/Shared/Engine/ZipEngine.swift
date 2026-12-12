import Foundation
import ZIPFoundation

/// ZIP (and .cbz comics). Plain ZIPs go through ZIPFoundation; password-protected
/// ones (ZipCrypto or AES) go through our own ZipReader. Both stream to disk.
enum ZipEngine {

    private static func openArchive(_ source: ArchiveSource) throws -> ZIPFoundation.Archive {
        do {
            return try ZIPFoundation.Archive(url: source.mainURL, accessMode: .read)
        } catch {
            throw ArchiveError.unreadable("It may be damaged or not a ZIP file.")
        }
    }

    /// True if any entry is encrypted (then we use ZipReader for everything).
    private static func encryptedDirectory(_ source: ArchiveSource) -> [ZipCentralEntry]? {
        guard let entries = try? ZipReader.entries(of: source.mainURL),
              entries.contains(where: \.isEncrypted) else { return nil }
        return entries
    }

    static func open(_ source: ArchiveSource, password: String?) throws -> ArchiveSummary {
        if let entries = encryptedDirectory(source) {
            let items = entries.compactMap { entry -> ArchiveItem? in
                guard let path = PathSanitizer.safeRelativePath(entry.name) else { return nil }
                return ArchiveItem(
                    id: entry.name,
                    path: path,
                    size: entry.isDirectory ? 0 : entry.uncompressedSize,
                    isDirectory: entry.isDirectory,
                    isEncrypted: entry.isEncrypted,
                    modified: entry.modified
                )
            }
            return ArchiveSummary(format: .zip, items: items, comment: nil, isMultiVolume: false,
                                  missingParts: false, needsPassword: (password ?? "").isEmpty)
        }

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
        return ArchiveSummary(format: .zip, items: items, comment: nil,
                              isMultiVolume: false, missingParts: false, needsPassword: false)
    }

    static func extract(_ source: ArchiveSource, password: String?, ids: Set<String>?, writer: ExtractionWriter) throws {
        if let entries = encryptedDirectory(source) {
            try extractEncrypted(source, entries: entries, password: password, ids: ids, writer: writer)
            return
        }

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

    private static func extractEncrypted(
        _ source: ArchiveSource,
        entries: [ZipCentralEntry],
        password: String?,
        ids: Set<String>?,
        writer: ExtractionWriter
    ) throws {
        for entry in entries where ids?.contains(entry.name) ?? true {
            try writer.throwIfCancelled()
            if entry.isDirectory {
                try writer.makeDirectory(entry.name)
                continue
            }
            try writer.beginFile(entry.name)
            do {
                try ZipReader.read(entry, from: source.mainURL, password: password) { writer.write($0) }
                try writer.endFile(modified: entry.modified)
            } catch {
                writer.abortFile()
                if let writeError = writer.writeError { throw writeError }
                if writer.cancelled { throw ArchiveError.cancelled }
                throw error
            }
        }
    }

    static func data(_ source: ArchiveSource, password: String?, id: String) throws -> Data {
        if let entries = encryptedDirectory(source) {
            guard let entry = entries.first(where: { $0.name == id }) else {
                throw ArchiveError.unreadable("File not found in archive.")
            }
            var result = Data()
            try ZipReader.read(entry, from: source.mainURL, password: password) { result.append($0); return true }
            return result
        }
        let archive = try openArchive(source)
        guard let entry = archive[id] else { throw ArchiveError.unreadable("File not found in archive.") }
        var result = Data()
        _ = try archive.extract(entry) { result.append($0) }
        return result
    }
}
