import Foundation
import RarKit

/// RAR (and .cbr comics), including multi-part archives and passwords.
enum RarEngine {

    static func open(_ source: ArchiveSource, password: String?) throws -> ArchiveSummary {
        let hasPassword = !(password ?? "").isEmpty

        let info: RarArchiveInfo
        let listing: RarListing
        do {
            info = try RarArchive.info(of: source.mainURL, password: password)
            listing = try RarArchive.entries(of: source.mainURL, password: password)
        } catch let error as RarKitError {
            throw map(error, hasPassword: hasPassword, encrypted: true)
        }

        let items = listing.entries.compactMap { entry -> ArchiveItem? in
            guard let path = PathSanitizer.safeRelativePath(entry.fileName) else { return nil }
            return ArchiveItem(
                id: entry.fileName,
                path: path,
                size: entry.uncompressedSize,
                isDirectory: entry.isDirectory,
                isEncrypted: entry.isEncrypted,
                modified: entry.modified
            )
        }

        return ArchiveSummary(
            format: .rar,
            items: items,
            comment: info.comment?.trimmingCharacters(in: .whitespacesAndNewlines),
            isMultiVolume: info.isVolume,
            missingParts: listing.missingVolume || (info.isVolume && !info.isFirstVolume),
            needsPassword: !hasPassword && items.contains { $0.isEncrypted }
        )
    }

    static func extract(_ source: ArchiveSource, password: String?, ids: Set<String>?, writer: ExtractionWriter) throws {
        let hasPassword = !(password ?? "").isEmpty
        var currentEncrypted = false
        do {
            try RarArchive.process(
                url: source.mainURL,
                password: password,
                select: { ids?.contains($0.fileName) ?? true },
                begin: { entry in
                    currentEncrypted = entry.isEncrypted
                    if entry.isDirectory {
                        try writer.makeDirectory(entry.fileName)
                    } else {
                        try writer.beginFile(entry.fileName)
                    }
                },
                data: { buffer in writer.write(buffer) },
                end: { entry in
                    if !entry.isDirectory { try writer.endFile(modified: entry.modified) }
                }
            )
        } catch let error as RarKitError {
            writer.abortFile()
            if let writeError = writer.writeError { throw writeError }
            if writer.cancelled { throw ArchiveError.cancelled }
            throw map(error, hasPassword: hasPassword, encrypted: currentEncrypted)
        } catch {
            writer.abortFile()
            throw error
        }
    }

    static func data(_ source: ArchiveSource, password: String?, id: String) throws -> Data {
        do {
            return try RarArchive.data(of: id, in: source.mainURL, password: password)
        } catch let error as RarKitError {
            throw map(error, hasPassword: !(password ?? "").isEmpty, encrypted: true)
        }
    }

    private static func map(_ error: RarKitError, hasPassword: Bool, encrypted: Bool) -> ArchiveError {
        switch error {
        case .missingPassword: return .passwordRequired
        case .badPassword: return .wrongPassword
        case .missingVolume: return .missingParts
        case .cancelled: return .cancelled
        case .badData:
            // Older RAR formats report a wrong password as corrupt data.
            if encrypted { return hasPassword ? .wrongPassword : .passwordRequired }
            return .unreadable("The data is damaged (CRC error).")
        case .badArchive, .unknownFormat: return .unreadable("It may be damaged or not a RAR file.")
        case .cannotOpen: return .unreadable("The file couldn't be opened.")
        case .noMemory: return .unreadable("Not enough memory.")
        case .readError: return .unreadable("Read error.")
        case .unknown(let code): return .unreadable("Error code \(code).")
        }
    }
}
