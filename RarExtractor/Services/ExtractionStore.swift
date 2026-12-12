import Foundation

/// Where things live on disk.
///
/// Extracted folders go in the app's Documents folder, which (thanks to
/// UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace in Info.plist)
/// shows up in the Files app under On My iPhone › RAR Extractor.
enum ExtractionStore {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Private scratch space for copies of archives the user opened.
    static var incoming: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Incoming", isDirectory: true)
    }

    /// A destination folder that doesn't exist yet: "Name", "Name 2", "Name 3"…
    /// - Parameter parent: where to put it (defaults to the app's own Documents folder).
    static func newFolder(named base: String, in parent: URL? = nil) -> URL {
        let parent = parent ?? documents
        let name = PathSanitizer.folderName(from: base)
        let fm = FileManager.default
        var candidate = parent.appendingPathComponent(name, isDirectory: true)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(name) \(counter)", isDirectory: true)
            counter += 1
        }
        return candidate
    }

    /// A link that opens Apple's Files app at the given folder.
    static func filesAppLink(for folder: URL) -> URL? {
        let path = folder.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? folder.path
        return URL(string: "shareddocuments://\(path)")
    }

    /// Contents of a folder: folders first, then files, in Finder-style name order.
    static func contents(of folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        )) ?? []
        let isDocumentsRoot = folder.standardizedFileURL.path == documents.standardizedFileURL.path
        return urls
            .filter { !(isDocumentsRoot && $0.lastPathComponent == "Inbox") }
            .sorted { a, b in
                if a.isDirectory != b.isDirectory { return a.isDirectory }
                return a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
            }
    }

    /// Copies a picked/opened file into our sandbox so unrar can read it by path.
    /// Handles security-scoped URLs and iCloud files that aren't downloaded yet.
    static func makeLocalCopy(of url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let folder = incoming.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(url.lastPathComponent)

        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { readableURL in
            do {
                try FileManager.default.copyItem(at: readableURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let coordinatorError { throw coordinatorError }
        if let copyError { throw copyError }
        return destination
    }

    /// Deletes a scratch copy made by `makeLocalCopy`.
    static func discardLocalCopy(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}

extension URL {
    var isDirectory: Bool {
        (try? resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }

    var fileSize: Int64 {
        Int64((try? resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    var modificationDate: Date? {
        try? resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}
