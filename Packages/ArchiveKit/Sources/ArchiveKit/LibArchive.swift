import CLibArchive
import Foundation

/// File-type bits (same values as libarchive's AE_IF* constants).
private let fileTypeMask: UInt32 = 0o170000
private let typeRegular: UInt32 = 0o100000
private let typeDirectory: UInt32 = 0o040000

public enum LibArchiveError: Error, Equatable, Sendable {
    case cannotOpen(String)
    case damaged(String)
    case encrypted
    case cancelled
    case writeFailed(String)
}

extension LibArchiveError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .cannotOpen(let detail): return "Couldn't open the archive. \(detail)"
        case .damaged(let detail): return "The archive is damaged. \(detail)"
        case .encrypted: return "This archive is password-protected."
        case .cancelled: return "Cancelled."
        case .writeFailed(let detail): return "Couldn't write the archive. \(detail)"
        }
    }
}

public struct LibArchiveEntry: Sendable, Hashable {
    public let path: String
    /// nil when the format doesn't record it up front (e.g. a single .gz file).
    public let size: UInt64?
    public let isDirectory: Bool
    public let isRegularFile: Bool
    public let isEncrypted: Bool
    public let modified: Date?
}

/// Streaming access to every format the system libarchive understands.
public enum LibArchive {

    /// Use `raw: true` for a single compressed file (.gz / .bz2 / .xz that isn't a tar).
    public static func entries(of url: URL, raw: Bool = false) throws -> [LibArchiveEntry] {
        let reader = try Reader(url: url, raw: raw, password: nil)
        var result: [LibArchiveEntry] = []
        while let entry = try reader.next() {
            result.append(entry)
            _ = archive_read_data_skip(reader.handle)
        }
        return result
    }

    /// Walks the archive once. For wanted regular files: `begin`, then `data`
    /// chunks (return false to cancel), then `end`. Wanted folders get begin/end only.
    public static func process(
        url: URL,
        raw: Bool = false,
        password: String? = nil,
        select: (LibArchiveEntry) -> Bool,
        begin: (LibArchiveEntry) throws -> Void,
        data: (UnsafeRawBufferPointer) -> Bool,
        end: (LibArchiveEntry) throws -> Void
    ) throws {
        let reader = try Reader(url: url, raw: raw, password: password)
        while let entry = try reader.next() {
            guard select(entry) else {
                _ = archive_read_data_skip(reader.handle)
                continue
            }
            try begin(entry)
            if entry.isRegularFile {
                if entry.isEncrypted && password == nil { throw LibArchiveError.encrypted }
                try reader.readData(into: data)
            } else {
                _ = archive_read_data_skip(reader.handle)
            }
            try end(entry)
        }
    }

    /// Reads one file fully into memory.
    public static func data(of path: String, in url: URL, raw: Bool = false) throws -> Data {
        var result = Data()
        var found = false
        try process(url: url, raw: raw,
                    select: { !found && $0.path == path },
                    begin: { _ in found = true },
                    data: { result.append(contentsOf: $0); return true },
                    end: { _ in })
        guard found else { throw LibArchiveError.damaged("File not found in archive.") }
        return result
    }

    // MARK: - Writing

    public enum OutputFormat: Sendable {
        case sevenZip
        case tarGz
    }

    /// Compresses a file or folder (keeping the folder's name at the top).
    /// `progress` gets the share done so far (0…1) and the file being added.
    public static func create(
        _ format: OutputFormat,
        from item: URL,
        to target: URL,
        isCancelled: () -> Bool = { false },
        progress: (Double, String) -> Void = { _, _ in }
    ) throws {
        guard let handle = archive_write_new() else { throw LibArchiveError.writeFailed("Out of memory.") }
        defer { _ = archive_write_free(handle) }

        switch format {
        case .sevenZip:
            _ = archive_write_set_format_7zip(handle)
            // LZMA2 if available; libarchive falls back on its own otherwise.
            _ = archive_write_set_options(handle, "7zip:compression=lzma2")
        case .tarGz:
            _ = archive_write_set_format_pax_restricted(handle)
            _ = archive_write_add_filter_gzip(handle)
        }

        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        guard archive_write_open_filename(handle, target.path) == ARCHIVE_OK else {
            throw LibArchiveError.writeFailed(errorString(handle))
        }

        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: item.path, isDirectory: &isDirectory)
        var items: [(path: String, url: URL, isDirectory: Bool)] = [(item.lastPathComponent, item, isDirectory.boolValue)]
        if isDirectory.boolValue {
            let base = item.standardizedFileURL.path
            let walker = FileManager.default.enumerator(at: item, includingPropertiesForKeys: [.isDirectoryKey],
                                                        options: [.skipsHiddenFiles])
            while let url = walker?.nextObject() as? URL {
                let full = url.standardizedFileURL.path
                guard full.hasPrefix(base) else { continue }
                let relative = String(full.dropFirst(base.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let dir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                items.append((item.lastPathComponent + "/" + relative, url, dir == true))
            }
        }

        // Total size, for the progress bar.
        var totalBytes: Int64 = 0
        for entryInfo in items where !entryInfo.isDirectory {
            let size = (try? FileManager.default.attributesOfItem(atPath: entryInfo.url.path))?[.size] as? NSNumber
            totalBytes += size?.int64Value ?? 0
        }
        var doneBytes: Int64 = 0
        progress(0, "")

        for entryInfo in items {
            if isCancelled() {
                try? FileManager.default.removeItem(at: target)
                throw LibArchiveError.cancelled
            }
            guard let entry = archive_entry_new() else { throw LibArchiveError.writeFailed("Out of memory.") }
            defer { archive_entry_free(entry) }

            let attributes = try? FileManager.default.attributesOfItem(atPath: entryInfo.url.path)
            let modified = (attributes?[.modificationDate] as? Date) ?? Date()
            archive_entry_set_pathname_utf8(entry, entryInfo.path)
            archive_entry_set_mtime(entry, time_t(modified.timeIntervalSince1970), 0)
            if entryInfo.isDirectory {
                archive_entry_set_filetype(entry, typeDirectory)
                archive_entry_set_perm(entry, 0o755)
                archive_entry_set_size(entry, 0)
            } else {
                let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
                archive_entry_set_filetype(entry, typeRegular)
                archive_entry_set_perm(entry, 0o644)
                archive_entry_set_size(entry, size)
            }
            guard archive_write_header(handle, entry) == ARCHIVE_OK else {
                throw LibArchiveError.writeFailed(errorString(handle))
            }
            if !entryInfo.isDirectory {
                let input = try FileHandle(forReadingFrom: entryInfo.url)
                defer { try? input.close() }
                while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
                    if isCancelled() {
                        try? FileManager.default.removeItem(at: target)
                        throw LibArchiveError.cancelled
                    }
                    let written = chunk.withUnsafeBytes { archive_write_data(handle, $0.baseAddress, $0.count) }
                    guard written >= 0 else { throw LibArchiveError.writeFailed(errorString(handle)) }
                    doneBytes += Int64(chunk.count)
                    if totalBytes > 0 {
                        // Held just below 100% until the archive is closed (7z finishes its work there).
                        progress(min(Double(doneBytes) / Double(totalBytes), 0.99), entryInfo.url.lastPathComponent)
                    }
                }
            }
            _ = archive_write_finish_entry(handle)
        }

        guard archive_write_close(handle) == ARCHIVE_OK else {
            throw LibArchiveError.writeFailed(errorString(handle))
        }
        progress(1, "")
    }

    // MARK: - Helpers

    fileprivate static func errorString(_ handle: OpaquePointer?) -> String {
        guard let handle, let cString = archive_error_string(handle) else { return "Unknown error." }
        return String(cString: cString)
    }

    /// One open archive for reading.
    fileprivate final class Reader {
        let handle: OpaquePointer

        init(url: URL, raw: Bool, password: String?) throws {
            guard let handle = archive_read_new() else { throw LibArchiveError.cannotOpen("Out of memory.") }
            self.handle = handle
            _ = archive_read_support_filter_all(handle)
            if raw {
                _ = archive_read_support_format_raw(handle)
            } else {
                _ = archive_read_support_format_all(handle)
            }
            if let password, !password.isEmpty {
                _ = archive_read_add_passphrase(handle, password)
            }
            guard archive_read_open_filename(handle, url.path, 1 << 16) == ARCHIVE_OK else {
                let message = LibArchive.errorString(handle)
                throw LibArchiveError.cannotOpen(message)
            }
        }

        deinit {
            _ = archive_read_free(handle)
        }

        func next() throws -> LibArchiveEntry? {
            var entryPointer: OpaquePointer?
            let status = archive_read_next_header(handle, &entryPointer)
            if status == ARCHIVE_EOF { return nil }
            guard status >= ARCHIVE_WARN, let entry = entryPointer else {
                throw LibArchiveError.damaged(LibArchive.errorString(handle))
            }

            var path = ""
            if let utf8 = archive_entry_pathname_utf8(entry) {
                path = String(cString: utf8)
            } else if let plain = archive_entry_pathname(entry) {
                path = String(cString: plain)
            }
            let type = UInt32(archive_entry_filetype(entry)) & fileTypeMask
            let sizeKnown = archive_entry_size_is_set(entry) != 0
            let size = archive_entry_size(entry)
            return LibArchiveEntry(
                path: path,
                size: sizeKnown && size >= 0 ? UInt64(size) : nil,
                isDirectory: type == typeDirectory,
                isRegularFile: type == typeRegular,
                isEncrypted: archive_entry_is_encrypted(entry) != 0,
                modified: archive_entry_mtime_is_set(entry) != 0
                    ? Date(timeIntervalSince1970: TimeInterval(archive_entry_mtime(entry))) : nil
            )
        }

        func readData(into sink: (UnsafeRawBufferPointer) -> Bool) throws {
            var buffer: UnsafeRawPointer?
            var size = 0
            var offset: Int64 = 0
            var position: Int64 = 0
            let zeros = [UInt8](repeating: 0, count: 1 << 16)

            while true {
                let status = archive_read_data_block(handle, &buffer, &size, &offset)
                if status == ARCHIVE_EOF { return }
                guard status >= ARCHIVE_WARN else {
                    let message = LibArchive.errorString(handle)
                    if message.localizedCaseInsensitiveContains("encrypt") || message.localizedCaseInsensitiveContains("passphrase") {
                        throw LibArchiveError.encrypted
                    }
                    throw LibArchiveError.damaged(message)
                }
                // Sparse files: fill gaps with zeros.
                while position < offset {
                    let gap = Int(min(offset - position, Int64(zeros.count)))
                    let keepGoing = zeros.withUnsafeBytes { sink(UnsafeRawBufferPointer(rebasing: $0[0..<gap])) }
                    guard keepGoing else { throw LibArchiveError.cancelled }
                    position += Int64(gap)
                }
                if let buffer, size > 0 {
                    guard sink(UnsafeRawBufferPointer(start: buffer, count: size)) else {
                        throw LibArchiveError.cancelled
                    }
                    position += Int64(size)
                }
            }
        }
    }
}
