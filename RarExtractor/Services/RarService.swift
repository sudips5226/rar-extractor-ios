import Foundation
import Unrar

/// Thin wrapper over Unrar.swift (which bundles RARLAB's official unrar code).
/// Everything here is synchronous and slow — call it off the main thread.
enum RarService {

    // MARK: - Reading

    static func open(fileURL: URL, password: String?) throws -> ArchiveSummary {
        let hasPassword = !(password ?? "").isEmpty

        let archive: Archive
        do {
            archive = try Archive(fileURL: fileURL, password: hasPassword ? password : nil)
        } catch {
            throw hasPassword ? RarError.wrongPassword : RarError.unreadable(error.localizedDescription)
        }

        // Some archives encrypt even the file list. We can't show anything without the password.
        if archive.isHeaderEncrypted && !hasPassword {
            throw RarError.passwordRequired
        }

        let entries: [Entry]
        do {
            entries = try archive.entries()
        } catch {
            if archive.isHeaderEncrypted { throw RarError.wrongPassword }
            throw RarError.unreadable(error.localizedDescription)
        }

        let items = entries.compactMap { entry -> ArchiveItem? in
            guard let path = PathSanitizer.safeRelativePath(entry.fileName) else { return nil }
            return ArchiveItem(
                id: entry.fileName,
                path: path,
                size: entry.uncompressedSize,
                compressedSize: entry.compressedSize,
                isDirectory: entry.directory,
                isEncrypted: entry.encrypted,
                modified: entry.modified
            )
        }
        .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }

        let comment: String? = archive.hasComment ? (try? archive.comment()) : nil

        return ArchiveSummary(
            items: items,
            comment: comment?.trimmingCharacters(in: .whitespacesAndNewlines),
            isMultiVolume: archive.isVolume,
            needsPassword: !hasPassword && items.contains { $0.isEncrypted }
        )
    }

    // MARK: - Extracting

    /// Extracts entries to `destination`, streaming each file to disk in chunks
    /// so big files don't have to fit in memory.
    ///
    /// - Parameters:
    ///   - onlyIDs: raw entry names to extract, or `nil` for everything.
    ///   - progress: called with (0…1, current file path). Throttled.
    ///   - isCancelled: checked between files.
    static func extract(
        archiveURL: URL,
        password: String?,
        onlyIDs: Set<String>?,
        to destination: URL,
        progress: @escaping @Sendable (Double, String) -> Void,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws {
        let hasPassword = !(password ?? "").isEmpty
        let archive = try Archive(fileURL: archiveURL, password: hasPassword ? password : nil)
        let entries = try archive.entries().filter { onlyIDs?.contains($0.fileName) ?? true }

        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        let totalBytes = max(1, entries.filter { !$0.directory }.reduce(UInt64(0)) { $0 + $1.uncompressedSize })
        var writtenBytes: UInt64 = 0
        var lastReported = -1.0

        for entry in entries {
            if isCancelled() { throw RarError.cancelled }
            guard let relativePath = PathSanitizer.safeRelativePath(entry.fileName) else { continue }
            let target = destination.appendingPathComponent(relativePath)

            if entry.directory {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }

            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard fm.createFile(atPath: target.path, contents: nil) else {
                throw RarError.unreadable("Couldn't create \(relativePath).")
            }
            let handle = try FileHandle(forWritingTo: target)
            var writeError: Error?

            progress(Double(writtenBytes) / Double(totalBytes), relativePath)

            do {
                try archive.extract(entry) { chunk, entryProgress in
                    // Stops unrar mid-file when the user taps Cancel or a write fails.
                    if isCancelled() || writeError != nil {
                        entryProgress.cancel()
                        return
                    }
                    do {
                        try handle.write(contentsOf: chunk)
                    } catch {
                        writeError = error
                    }
                    writtenBytes += UInt64(chunk.count)
                    let fraction = min(1, Double(writtenBytes) / Double(totalBytes))
                    if fraction - lastReported >= 0.005 {   // report every 0.5%
                        lastReported = fraction
                        progress(fraction, relativePath)
                    }
                }
            } catch {
                try? handle.close()
                try? fm.removeItem(at: target)
                if isCancelled() { throw RarError.cancelled }
                if let writeError { throw writeError }
                if entry.encrypted {
                    throw hasPassword ? RarError.wrongPassword : RarError.passwordRequired
                }
                throw RarError.unreadable("\(relativePath): \(error.localizedDescription)")
            }

            try handle.close()
            if let writeError {
                try? fm.removeItem(at: target)
                throw writeError   // most likely: the iPhone is out of storage
            }
            try? fm.setAttributes([.modificationDate: entry.modified], ofItemAtPath: target.path)
        }

        progress(1, "")
    }
}
