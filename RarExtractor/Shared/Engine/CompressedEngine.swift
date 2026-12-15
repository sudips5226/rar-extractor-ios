import Foundation
import SWCompression
import os

/// 7z, TAR (plain, .gz, .bz2, .xz) and single .gz / .bz2 / .xz files, via SWCompression.
/// This is the backup reader for files libarchive can't read. It decompresses in memory, so before
/// it starts it checks the unpacked size against the memory iOS will actually let this process use,
/// and refuses with a clear message instead of being shut down by iOS halfway through.
enum CompressedEngine {

    private struct LoadedEntry {
        let name: String
        let type: ContainerEntryType
        let data: Data?
        let modified: Date?
    }

    /// A hard ceiling on the compressed size, whatever the memory check says.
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
                try checkMemory(source, unpacked: estimatedUnpackedSize(source), copies: 1)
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
        // The whole archive ends up in memory (for a .tar.gz twice: the .tar, then its files).
        let copies = [.tarGz, .tarBz2, .tarXz].contains(source.format) ? 2 : 1
        try checkMemory(source, unpacked: try unpackedSize(source), copies: copies)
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

    /// The size of everything inside, read from the file list where the format has one.
    private static func unpackedSize(_ source: ArchiveSource) throws -> Int64 {
        switch source.format {
        case .sevenZip:
            let info = (try? SevenZipContainer.info(container: mapped(source))) ?? []
            return info.reduce(Int64(0)) { $0 + Int64($1.size ?? 0) }
        case .tar:
            let info = (try? TarContainer.info(container: mapped(source))) ?? []
            return info.reduce(Int64(0)) { $0 + Int64($1.size ?? 0) }
        default:
            return estimatedUnpackedSize(source)
        }
    }

    /// For .gz the unpacked size is in the last 4 bytes (if under 4 GB); otherwise assume
    /// it unpacks to about 5 times its size, which is typical for text-heavy archives.
    private static func estimatedUnpackedSize(_ source: ArchiveSource) -> Int64 {
        let compressed = source.mainURL.fileSize
        if source.format == .gzip || source.format == .tarGz,
           let handle = try? FileHandle(forReadingFrom: source.mainURL) {
            defer { try? handle.close() }
            if compressed >= 4, (try? handle.seek(toOffset: UInt64(compressed - 4))) != nil,
               let tail = try? handle.read(upToCount: 4), tail.count == 4 {
                let size = Int64(tail[0]) | Int64(tail[1]) << 8 | Int64(tail[2]) << 16 | Int64(tail[3]) << 24
                // The field wraps at 4 GB, so it can't be smaller than the compressed file.
                if size >= compressed { return size }
            }
        }
        return compressed * 5
    }

    /// Refuses (with a clear message) when unpacking would need more memory than iOS allows this process.
    private static func checkMemory(_ source: ArchiveSource, unpacked: Int64, copies: Int) throws {
        let available = Int64(os_proc_available_memory())
        // 0 means iOS didn't say (simulator, Mac): fall back to the fixed limit only.
        guard available > 0 else { return }
        let needed = unpacked * Int64(copies)
        if needed > available * 7 / 10 {
            throw ArchiveError.unsupported(String(localized:
                "This \(source.format.displayName) file unpacks to about \(ByteCountFormatter.string(fromByteCount: unpacked, countStyle: .file)), which is more than UnboxR's backup reader can hold in this iPhone's memory. It may also be damaged. Try opening it on a computer."))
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
                return .unsupported(String(localized: "Password-protected 7z archives can't be opened yet. Support is coming in an update. RAR and ZIP passwords already work."))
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
