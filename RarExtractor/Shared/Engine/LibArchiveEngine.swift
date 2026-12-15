// Left out of builds made with NO_LIBARCHIVE (see scripts/without-libarchive.sh).
#if !NO_LIBARCHIVE
import Foundation
import ArchiveKit

/// 7z, TAR (+ .gz/.bz2/.xz), single .gz/.bz2/.xz, ISO, CAB, LZH, XAR, CPIO and AR
/// through the system libarchive. Streams, so file size doesn't matter.
enum LibArchiveEngine {

    static func open(_ source: ArchiveSource) throws -> ArchiveSummary {
        let raw = source.format.isSingleCompressedFile
        let entries: [LibArchiveEntry]
        do {
            entries = try LibArchive.entries(of: source.mainURL, raw: raw)
        } catch let error as LibArchiveError {
            throw map(error)
        }
        if entries.contains(where: \.isEncrypted) {
            throw ArchiveError.unsupported(source.format == .sevenZip
                ? passwordSevenZipMessage
                : String(localized: "Password-protected \(source.format.displayName) archives aren't supported yet."))
        }

        var seen = Set<String>()
        let items = entries.compactMap { entry -> ArchiveItem? in
            guard entry.isDirectory || entry.isRegularFile, seen.insert(entry.path).inserted else { return nil }
            let name = raw ? source.displayName : entry.path
            guard let path = PathSanitizer.safeRelativePath(name) else { return nil }
            return ArchiveItem(
                id: entry.path,
                path: path,
                size: entry.isDirectory ? 0 : entry.size,
                isDirectory: entry.isDirectory,
                isEncrypted: false,
                modified: entry.modified
            )
        }
        guard !items.isEmpty || !entries.isEmpty else {
            throw ArchiveError.unreadable("The archive is empty or damaged.")
        }
        return ArchiveSummary(format: source.format, items: items, comment: nil,
                              isMultiVolume: false, missingParts: false, needsPassword: false)
    }

    static func extract(_ source: ArchiveSource, ids: Set<String>?, writer: ExtractionWriter) throws {
        let raw = source.format.isSingleCompressedFile
        do {
            try LibArchive.process(
                url: source.mainURL,
                raw: raw,
                select: { ($0.isDirectory || $0.isRegularFile) && (ids?.contains($0.path) ?? true) },
                begin: { entry in
                    let name = raw ? source.displayName : entry.path
                    if entry.isDirectory {
                        try writer.makeDirectory(name)
                    } else {
                        try writer.beginFile(name)
                    }
                },
                data: { writer.write($0) },
                end: { entry in
                    if !entry.isDirectory { try writer.endFile(modified: entry.modified) }
                }
            )
        } catch let error as LibArchiveError {
            writer.abortFile()
            if let writeError = writer.writeError { throw writeError }
            if writer.cancelled { throw ArchiveError.cancelled }
            throw map(error)
        } catch {
            writer.abortFile()
            throw error
        }
    }

    static func data(_ source: ArchiveSource, id: String) throws -> Data {
        do {
            return try LibArchive.data(of: id, in: source.mainURL, raw: source.format.isSingleCompressedFile)
        } catch let error as LibArchiveError {
            throw map(error)
        }
    }

    static let passwordSevenZipMessage = String(localized: "Password-protected 7z archives can't be opened yet. Support is coming in an update. RAR and ZIP passwords already work.")

    private static func map(_ error: LibArchiveError) -> ArchiveError {
        switch error {
        case .cannotOpen(let message), .damaged(let message), .writeFailed(let message):
            let lower = message.lowercased()
            // 7z with "Encrypt file names": libarchive can't even read the file list.
            if lower.contains("encrypt") || lower.contains("passphrase") {
                return .unsupported(passwordSevenZipMessage)
            }
            // A 7z made with 7-Zip's most extreme settings can need more memory than iOS allows.
            if lower.contains("allocate") || lower.contains("out of memory") {
                return .unsupported(String(localized: "This archive needs more memory to unpack than this iPhone allows. It was probably made with 7-Zip's highest compression settings. Try opening it on a computer."))
            }
            return .unreadable(message)
        case .encrypted:
            return .unsupported(passwordSevenZipMessage)
        case .cancelled:
            return .cancelled
        }
    }
}
#endif
