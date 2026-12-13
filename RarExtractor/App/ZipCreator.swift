import Foundation
import ZIPFoundation
#if !NO_LIBARCHIVE
import ArchiveKit
#endif

/// Compresses a file or folder into an archive.
///
/// The archive is built in a scratch folder first, then saved next to the
/// item. If iOS doesn't let us write there (e.g. compressing a whole folder
/// added from the sidebar: we only have access to that folder, not the one
/// around it) it goes inside the folder itself, and failing that into
/// Extracted Files.
enum ZipCreator {
    enum Format: Sendable { case zip, sevenZip, tarGz, encryptedZip(password: String) }

    struct Result: Sendable {
        let archive: URL
        /// True when it couldn't go next to the original and was saved elsewhere.
        let movedElsewhere: Bool
    }

    /// Several items → one archive named "Archive" (or "Archive 2"…) holding
    /// them all. The items are cloned into a scratch folder first; on the same
    /// disk that's instant and uses no extra space.
    static func compress(_ items: [URL], as format: Format) throws -> Result {
        guard let first = items.first else { throw CocoaError(.fileNoSuchFile) }
        if items.count == 1 { return try compress(first, as: format) }

        let stageRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("stage-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stageRoot) }
        let stage = stageRoot.appendingPathComponent(String(localized: "Archive"), isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        for item in items {
            let target = ExtractionStore.uniqueURL(for: item.lastPathComponent, in: stage)
            try ExtractionStore.copyCoordinated(from: item, to: target)
        }
        return try compress(stage, as: format, savingNextTo: first)
    }

    static func compress(_ item: URL, as format: Format) throws -> Result {
        try compress(item, as: format, savingNextTo: item)
    }

    /// Builds the archive from `item`; saves it beside `anchor` if allowed.
    private static func compress(_ item: URL, as format: Format, savingNextTo anchor: URL) throws -> Result {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("compress-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let name = baseName(item) + "." + fileExtension(format)
        let built = scratch.appendingPathComponent(name)
        try build(item, into: built, format: format)

        var destinations = [anchor.deletingLastPathComponent()]
        if anchor.isDirectory && anchor == item { destinations.append(anchor) }
        destinations.append(ExtractionStore.documents)

        var lastError: Error?
        for (index, folder) in destinations.enumerated() {
            let target = ExtractionStore.uniqueURL(for: name, in: folder)
            do {
                try save(built, to: target)
                return Result(archive: target, movedElsewhere: index > 0)
            } catch {
                lastError = error
            }
        }
        throw lastError ?? CocoaError(.fileWriteNoPermission)
    }

    /// Old entry point kept for callers that just want a ZIP next to the item.
    static func zip(_ item: URL) throws -> URL {
        try compress(item, as: .zip).archive
    }

    /// 7z / TAR.GZ creation needs libarchive.
    static var canCreate7zAndTar: Bool {
        #if NO_LIBARCHIVE
        return false
        #else
        return true
        #endif
    }

    private static func build(_ item: URL, into target: URL, format: Format) throws {
        switch format {
        case .zip:
            try FileManager().zipItem(at: item, to: target, shouldKeepParent: true, compressionMethod: .deflate)
        case .encryptedZip(let password):
            try SecureZipWriter.create(from: item, to: target, password: password)
        case .sevenZip:
            #if NO_LIBARCHIVE
            throw ArchiveError.unsupported(String(localized: "7z creation isn't available."))
            #else
            try LibArchive.create(.sevenZip, from: item, to: target)
            #endif
        case .tarGz:
            #if NO_LIBARCHIVE
            throw ArchiveError.unsupported(String(localized: "TAR.GZ creation isn't available."))
            #else
            try LibArchive.create(.tarGz, from: item, to: target)
            #endif
        }
    }

    /// Moves the finished archive into place, telling cloud providers about it.
    private static func save(_ built: URL, to target: URL) throws {
        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinatorError) { url in
            do { try FileManager.default.copyItem(at: built, to: url) } catch { copyError = error }
        }
        if let coordinatorError { throw coordinatorError }
        if let copyError { throw copyError }
    }

    private static func fileExtension(_ format: Format) -> String {
        switch format {
        case .zip, .encryptedZip: return "zip"
        case .sevenZip: return "7z"
        case .tarGz: return "tar.gz"
        }
    }

    private static func baseName(_ item: URL) -> String {
        item.isDirectory ? item.lastPathComponent : item.deletingPathExtension().lastPathComponent
    }
}
