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
    ///
    /// `control` can pause or stop the work; `progress` gets the share done
    /// (0…1) and the file being added, from the worker thread.
    static func compress(
        _ items: [URL],
        as format: Format,
        control: CompressionControl? = nil,
        progress: @escaping @Sendable (Double, String) -> Void = { _, _ in }
    ) throws -> Result {
        guard let first = items.first else { throw CocoaError(.fileNoSuchFile) }
        if items.count == 1 { return try compress(first, as: format, savingNextTo: first, control: control, progress: progress) }

        let stageRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("stage-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stageRoot) }
        let stage = stageRoot.appendingPathComponent(String(localized: "Archive"), isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        for item in items {
            if control?.checkpoint() == true { throw ArchiveError.cancelled }
            let target = ExtractionStore.uniqueURL(for: item.lastPathComponent, in: stage)
            try ExtractionStore.copyCoordinated(from: item, to: target)
        }
        return try compress(stage, as: format, savingNextTo: first, control: control, progress: progress)
    }

    /// Create Archive (home screen): copies the picked items (from anywhere the Files picker
    /// can reach) into scratch space, builds `<name>.<ext>` from them and saves it in `folder`.
    /// One item keeps its own name inside the archive; several go into a folder called `name`.
    static func create(
        _ items: [URL],
        as format: Format,
        named name: String,
        in folder: URL,
        control: CompressionControl? = nil,
        progress: @escaping @Sendable (Double, String) -> Void = { _, _ in }
    ) throws -> Result {
        guard !items.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        let cleanName = PathSanitizer.folderName(from: name.trimmingCharacters(in: .whitespacesAndNewlines))
        let archiveName = cleanName.isEmpty ? String(localized: "Archive") : cleanName

        let stageRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("create-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stageRoot) }
        try FileManager.default.createDirectory(at: stageRoot, withIntermediateDirectories: true)

        let source: URL
        if items.count == 1 {
            source = stageRoot.appendingPathComponent(items[0].lastPathComponent)
            try ExtractionStore.copyCoordinated(from: items[0], to: source)
        } else {
            source = stageRoot.appendingPathComponent(archiveName, isDirectory: true)
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            for item in items {
                if control?.checkpoint() == true { throw ArchiveError.cancelled }
                let target = ExtractionStore.uniqueURL(for: item.lastPathComponent, in: source)
                try ExtractionStore.copyCoordinated(from: item, to: target)
            }
        }
        if control?.checkpoint() == true { throw ArchiveError.cancelled }

        let scratch = stageRoot.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let fileName = archiveName + "." + fileExtension(format)
        let built = scratch.appendingPathComponent(fileName)
        try build(source, into: built, format: format, control: control, progress: progress)
        if control?.checkpoint() == true { throw ArchiveError.cancelled }

        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let target = ExtractionStore.uniqueURL(for: fileName, in: folder)
        try save(built, to: target)
        return Result(archive: target, movedElsewhere: false)
    }

    static func compress(_ item: URL, as format: Format) throws -> Result {
        try compress(item, as: format, savingNextTo: item, control: nil, progress: { _, _ in })
    }

    /// Builds the archive from `item`; saves it beside `anchor` if allowed.
    private static func compress(
        _ item: URL,
        as format: Format,
        savingNextTo anchor: URL,
        control: CompressionControl?,
        progress: @escaping @Sendable (Double, String) -> Void
    ) throws -> Result {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("compress-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let name = baseName(item) + "." + fileExtension(format)
        let built = scratch.appendingPathComponent(name)
        try build(item, into: built, format: format, control: control, progress: progress)
        if control?.checkpoint() == true { throw ArchiveError.cancelled }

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

    private static func build(
        _ item: URL,
        into target: URL,
        format: Format,
        control: CompressionControl?,
        progress: @escaping @Sendable (Double, String) -> Void
    ) throws {
        let stop: () -> Bool = { control?.checkpoint() ?? false }
        switch format {
        case .zip:
            // ZIPFoundation reports through a Progress object. Its updates arrive
            // on this (worker) thread, so pausing there pauses the zipping.
            let tracker = Progress()
            let observation = tracker.observe(\.fractionCompleted) { tracker, _ in
                if control?.checkpoint() == true {
                    tracker.cancel()
                    return
                }
                progress(min(tracker.fractionCompleted, 0.99), "")
            }
            defer { observation.invalidate() }
            do {
                try FileManager().zipItem(at: item, to: target, shouldKeepParent: true,
                                          compressionMethod: .deflate, progress: tracker)
            } catch {
                if control?.isCancelled == true { throw ArchiveError.cancelled }
                throw error
            }
            progress(1, "")
        case .encryptedZip(let password):
            try SecureZipWriter.create(from: item, to: target, password: password,
                                       isCancelled: stop, progress: { progress($0, $1) })
        case .sevenZip:
            #if NO_LIBARCHIVE
            throw ArchiveError.unsupported(String(localized: "7z creation isn't available."))
            #else
            do {
                try LibArchive.create(.sevenZip, from: item, to: target,
                                      isCancelled: stop, progress: { progress($0, $1) })
            } catch LibArchiveError.cancelled {
                throw ArchiveError.cancelled
            }
            #endif
        case .tarGz:
            #if NO_LIBARCHIVE
            throw ArchiveError.unsupported(String(localized: "TAR.GZ creation isn't available."))
            #else
            do {
                try LibArchive.create(.tarGz, from: item, to: target,
                                      isCancelled: stop, progress: { progress($0, $1) })
            } catch LibArchiveError.cancelled {
                throw ArchiveError.cancelled
            }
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
