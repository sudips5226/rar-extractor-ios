import Foundation
import SWCompression

/// 7z, TAR (plain, .gz, .bz2, .xz) and single .gz / .bz2 / .xz files, via SWCompression.
/// These formats are decompressed in memory, so very large files are refused.
enum CompressedEngine {

    private struct LoadedEntry {
        let name: String
        let type: ContainerEntryType
        let data: Data?
        let modified: Date?
    }

    /// Compressed files bigger than this aren't opened (they'd run the phone out of memory).
    static let sizeLimit: Int64 = 1_500_000_000

    // Keeps the last decompressed archive around so paging through a .cb7
    // comic doesn't decompress everything for every page.
    private static let cacheLock = NSLock()
    private static var cachedURL: URL?
    private static var cachedEntries: [LoadedEntry] = []

    static func canHandle(_ format: ArchiveFormat) -> Bool {
        [.sevenZip, .tar, .tarGz, .tarBz2, .tarXz, .gzip, .bzip2, .xz].contains(format)
    }

    // MARK: - Open

    static func open(_ source: ArchiveSource) throws -> ArchiveSummary {
        try checkSize(source)
        var items: [ArchiveItem] = []
        do {
            switch source.format {
            case .sevenZip:
                items = try SevenZipContainer.info(container: mapped(source)).compactMap { item(from: $0) }
            case .tar:
                items = try TarContainer.info(container: mapped(source)).compactMap { item(from: $0) }
            case .tarGz, .tarBz2, .tarXz:
                items = try TarContainer.info(container: tarData(source)).compactMap { item(from: $0) }
            case .gzip, .bzip2, .xz:
                items = [ArchiveItem(id: source.displayName, path: PathSanitizer.folderName(from: source.displayName),
                                     size: nil, isDirectory: false, isEncrypted: false, modified: nil)]
            default:
                throw ArchiveError.notAnArchive
            }
        } catch let error as ArchiveError {
            throw error
        } catch {
            throw map(error)
        }

        // Drop duplicate names (keep the first) so IDs stay unique.
        var seen = Set<String>()
        items = items.filter { seen.insert($0.id).inserted }

        return ArchiveSummary(format: source.format, items: items, comment: nil,
                              isMultiVolume: false, missingParts: false, needsPassword: false)
    }

    // MARK: - Extract

    static func extract(_ source: ArchiveSource, ids: Set<String>?, writer: ExtractionWriter) throws {
        let entries = try load(source)
        for entry in entries where ids?.contains(entry.name) ?? true {
            try writer.throwIfCancelled()
            switch entry.type {
            case .directory:
                try writer.makeDirectory(entry.name)
            case .regular, .contiguous:
                try writer.beginFile(entry.name)
                let data = entry.data ?? Data()
                let chunkSize = 1 << 20
                var offset = 0
                while offset < data.count {
                    let end = min(offset + chunkSize, data.count)
                    guard writer.write(data.subdata(in: offset..<end)) else { break }
                    offset = end
                }
                if writer.writeError != nil || writer.cancelled {
                    writer.abortFile()
                    if let writeError = writer.writeError { throw writeError }
                    throw ArchiveError.cancelled
                }
                try writer.endFile(modified: entry.modified)
            default:
                continue  // links, devices, etc.
            }
        }
    }

    static func data(_ source: ArchiveSource, id: String) throws -> Data {
        guard let entry = try load(source).first(where: { $0.name == id }) else {
            throw ArchiveError.unreadable("File not found in archive.")
        }
        return entry.data ?? Data()
    }

    // MARK: - Helpers

    private static func load(_ source: ArchiveSource) throws -> [LoadedEntry] {
        cacheLock.lock()
        if cachedURL == source.mainURL {
            let entries = cachedEntries
            cacheLock.unlock()
            return entries
        }
        cacheLock.unlock()

        try checkSize(source)
        let entries: [LoadedEntry]
        do {
            switch source.format {
            case .sevenZip:
                entries = try SevenZipContainer.open(container: mapped(source)).map {
                    LoadedEntry(name: $0.info.name, type: $0.info.type, data: $0.data, modified: $0.info.modificationTime)
                }
            case .tar:
                entries = try TarContainer.open(container: mapped(source)).map {
                    LoadedEntry(name: $0.info.name, type: $0.info.type, data: $0.data, modified: $0.info.modificationTime)
                }
            case .tarGz, .tarBz2, .tarXz:
                entries = try TarContainer.open(container: tarData(source)).map {
                    LoadedEntry(name: $0.info.name, type: $0.info.type, data: $0.data, modified: $0.info.modificationTime)
                }
            case .gzip:
                entries = [LoadedEntry(name: source.displayName, type: .regular,
                                       data: try GzipArchive.unarchive(archive: mapped(source)), modified: nil)]
            case .bzip2:
                entries = [LoadedEntry(name: source.displayName, type: .regular,
                                       data: try BZip2.decompress(data: mapped(source)), modified: nil)]
            case .xz:
                entries = [LoadedEntry(name: source.displayName, type: .regular,
                                       data: try XZArchive.unarchive(archive: mapped(source)), modified: nil)]
            default:
                throw ArchiveError.notAnArchive
            }
        } catch let error as ArchiveError {
            throw error
        } catch {
            throw map(error)
        }

        cacheLock.lock()
        cachedURL = source.mainURL
        cachedEntries = entries
        cacheLock.unlock()
        return entries
    }

    /// Releases the cached archive (call when the archive screen closes).
    static func clearCache() {
        cacheLock.lock()
        cachedURL = nil
        cachedEntries = []
        cacheLock.unlock()
    }

    private static func item(from info: some ContainerEntryInfo) -> ArchiveItem? {
        guard info.type == .regular || info.type == .directory || info.type == .contiguous,
              let path = PathSanitizer.safeRelativePath(info.name) else { return nil }
        return ArchiveItem(
            id: info.name,
            path: path,
            size: info.size.map { UInt64(max(0, $0)) },
            isDirectory: info.type == .directory,
            isEncrypted: false,
            modified: info.modificationTime
        )
    }

    private static func mapped(_ source: ArchiveSource) throws -> Data {
        try Data(contentsOf: source.mainURL, options: .alwaysMapped)
    }

    private static func tarData(_ source: ArchiveSource) throws -> Data {
        let compressed = try mapped(source)
        switch source.format {
        case .tarGz: return try GzipArchive.unarchive(archive: compressed)
        case .tarBz2: return try BZip2.decompress(data: compressed)
        case .tarXz: return try XZArchive.unarchive(archive: compressed)
        default: return compressed
        }
    }

    private static func checkSize(_ source: ArchiveSource) throws {
        if source.mainURL.fileSize > sizeLimit {
            throw ArchiveError.unsupported(
                "This \(source.format.displayName) file is too large to open on iPhone (over 1.5 GB). RAR and ZIP files of any size work.")
        }
    }

    private static func map(_ error: Error) -> ArchiveError {
        if let error = error as? SevenZipError {
            switch error {
            case .encryptionNotSupported:
                return .unsupported("Password-protected 7z archives aren't supported yet.")
            case .compressionNotSupported:
                return .unsupported("This 7z file uses a compression method that isn't supported.")
            case .multiStreamNotSupported, .additionalStreamsNotSupported, .externalNotSupported:
                return .unsupported("This kind of 7z archive isn't supported yet.")
            default:
                return .unreadable("It may be damaged.")
            }
        }
        return .unreadable("It may be damaged.")
    }
}
