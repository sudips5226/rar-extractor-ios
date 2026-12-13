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
    ///
    /// Pass `download` to hear about files that first have to come down from
    /// Google Drive, OneDrive or iCloud, and to be able to cancel that.
    static func copyCoordinated(from url: URL, to destination: URL, download: CloudDownload? = nil) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        defer { download?.finish() }

        // Google Drive's and OneDrive's Files connection is sometimes asleep or
        // drops mid-way ("Couldn't communicate with a helper application").
        // Nudge it to download and try again a couple of times before giving up.
        let waits: [TimeInterval] = [0, 2, 5]
        var lastError: Error?
        for (attempt, wait) in waits.enumerated() {
            if attempt > 0 {
                try? FileManager.default.removeItem(at: destination)
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                try sleep(wait, cancelledBy: download)
            }
            if download?.isCancelled == true { throw CocoaError(.userCancelled) }
            do {
                try copyOnce(from: url, to: destination, download: download)
                return
            } catch {
                if download?.isCancelled == true { throw CocoaError(.userCancelled) }
                guard CloudReadError.isProviderHiccup(error) else { throw error }
                lastError = error
            }
        }
        throw CloudReadError.providerNotResponding(fileName: url.lastPathComponent, underlying: lastError)
    }

    private static func copyOnce(from url: URL, to destination: URL, download: CloudDownload?) throws {
        let coordinator = NSFileCoordinator()
        download?.begin(url: url, coordinator: coordinator)

        var coordinatorError: NSError?
        var copyError: Error?
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { readableURL in
            do {
                try FileManager.default.copyItem(at: readableURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let coordinatorError { throw coordinatorError }
        if let copyError { throw copyError }
    }

    /// Waits in small steps so Cancel still works.
    private static func sleep(_ seconds: TimeInterval, cancelledBy download: CloudDownload?) throws {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if download?.isCancelled == true { throw CocoaError(.userCancelled) }
            Thread.sleep(forTimeInterval: 0.2)
        }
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

    /// Renames a file or folder, coordinating with its cloud provider if it has one.
    static func rename(_ url: URL, to newName: String) throws -> URL {
        let target = url.deletingLastPathComponent().appendingPathComponent(PathSanitizer.folderName(from: newName))
        guard target != url else { return url }
        if FileManager.default.fileExists(atPath: target.path) {
            throw CocoaError(.fileWriteFileExists)
        }
        var coordinatorError: NSError?
        var moveError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMoving,
                                       writingItemAt: target, options: .forReplacing,
                                       error: &coordinatorError) { from, to in
            do { try FileManager.default.moveItem(at: from, to: to) } catch { moveError = error }
        }
        if let coordinatorError { throw coordinatorError }
        if let moveError { throw moveError }
        return target
    }

    /// Makes "New Folder", "New Folder 2"… inside `parent`.
    static func makeFolder(in parent: URL, named name: String) throws -> URL {
        let target = uniqueURL(for: PathSanitizer.folderName(from: name), in: parent)
        var coordinatorError: NSError?
        var createError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: [], error: &coordinatorError) { url in
            do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false) } catch { createError = error }
        }
        if let coordinatorError { throw coordinatorError }
        if let createError { throw createError }
        return target
    }

    /// True for folders inside our own sandbox (Extracted Files, the vault…),
    /// false for folders picked from Google Drive, OneDrive, iCloud Drive…
    static func isInsideApp(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().standardizedFileURL.path
        return path == home || path.hasPrefix(home + "/")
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
