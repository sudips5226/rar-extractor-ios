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

    /// Scratch space for single files pulled out for a quick preview.
    static var previews: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Previews", isDirectory: true)
    }

    static func newIncomingFolder() throws -> URL {
        let folder = incoming.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func newPreviewFolder() throws -> URL {
        let folder = previews.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Clears scratch copies left behind if the app was closed mid-session.
    static func clearScratch() {
        try? FileManager.default.removeItem(at: incoming)
        try? FileManager.default.removeItem(at: previews)
    }

    /// A destination folder that doesn't exist yet: "Name", "Name 2", "Name 3"…
    /// - Parameter parent: where to put it (defaults to the app's own Documents folder).
    static func newFolder(named base: String, in parent: URL? = nil) -> URL {
        uniqueURL(for: PathSanitizer.folderName(from: base), in: parent ?? documents)
    }

    /// "Name.zip", "Name 2.zip"… inside `parent`.
    static func uniqueURL(for fileName: String, in parent: URL) -> URL {
        let fm = FileManager.default
        let ext = (fileName as NSString).pathExtension
        let stem = (fileName as NSString).deletingPathExtension
        var candidate = parent.appendingPathComponent(fileName)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            let name = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            candidate = parent.appendingPathComponent(name)
            counter += 1
        }
        return candidate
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

    /// Copies a picked/opened file into our sandbox. Handles security-scoped URLs
    /// and iCloud files that aren't downloaded yet. On the same disk this is an
    /// instant APFS clone, so it doesn't use extra space.
    static func copyCoordinated(from url: URL, to destination: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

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
    }

    /// Deletes the user's original archive file(s) wherever they live.
    static func deleteOriginals(_ urls: [URL]) throws {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            var coordinatorError: NSError?
            var deleteError: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &coordinatorError) { target in
                do {
                    try FileManager.default.removeItem(at: target)
                } catch {
                    deleteError = error
                }
            }
            if let coordinatorError { throw coordinatorError }
            if let deleteError { throw deleteError }
        }
    }

    /// A link that opens Apple's Files app at the given folder.
    static func filesAppLink(for folder: URL) -> URL? {
        let path = folder.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? folder.path
        return URL(string: "shareddocuments://\(path)")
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
