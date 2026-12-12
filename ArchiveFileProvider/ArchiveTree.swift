import FileProvider
import UniformTypeIdentifiers

/// Maps the archives in the shared App Group folder to a tree of Files-app items.
///
/// Identifiers:
///   "A|<archive>"          an archive, shown as a folder
///   "E|<archive>|<path>"   a file or folder inside it
enum ArchiveTree {

    // MARK: - Archives

    static func archivesFolder() throws -> URL {
        guard let folder = AppGroup.browsableArchives else {
            throw NSFileProviderError(.notAuthenticated)
        }
        return folder
    }

    static func archiveNames() -> [String] {
        guard let folder = AppGroup.browsableArchives else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted()
    }

    static func archiveIdentifier(_ name: String) -> NSFileProviderItemIdentifier {
        NSFileProviderItemIdentifier("A|" + name)
    }

    static func entryIdentifier(_ archive: String, _ path: String) -> NSFileProviderItemIdentifier {
        NSFileProviderItemIdentifier("E|" + archive + "|" + path)
    }

    static func syncAnchor() -> NSFileProviderSyncAnchor {
        NSFileProviderSyncAnchor((try? JSONEncoder().encode(archiveNames())) ?? Data())
    }

    // MARK: - Listing (cached per archive)

    private struct Listing {
        let source: ArchiveSource
        let summary: ArchiveSummary
        let files: [String: ArchiveItem]      // path → file
        let directories: Set<String>          // every folder path, including implied ones
    }

    private static let lock = NSLock()
    private static var cache: [String: Listing] = [:]

    private static func listing(for archive: String) throws -> Listing {
        lock.lock()
        if let cached = cache[archive] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let folder = try archivesFolder().appendingPathComponent(archive, isDirectory: true)
        guard let source = ArchiveImporter.preparedSource(in: folder, displayName: archive) else {
            throw NSFileProviderError(.noSuchItem)
        }
        let summary = try ArchiveEngine.open(source, password: nil)

        var files: [String: ArchiveItem] = [:]
        var directories = Set<String>()
        for item in summary.items {
            if item.isDirectory {
                directories.insert(item.path)
            } else {
                files[item.path] = item
            }
            // Every parent folder exists even if the archive doesn't list it.
            var parent = (item.path as NSString).deletingLastPathComponent
            while !parent.isEmpty {
                directories.insert(parent)
                parent = (parent as NSString).deletingLastPathComponent
            }
        }

        let result = Listing(source: source, summary: summary, files: files, directories: directories)
        lock.lock()
        cache[archive] = result
        lock.unlock()
        return result
    }

    // MARK: - Items

    static func item(for identifier: NSFileProviderItemIdentifier) throws -> NSFileProviderItem {
        if identifier == .rootContainer {
            return ArchiveItemFP(identifier: .rootContainer, parent: .rootContainer, filename: "Archives",
                                 isFolder: true, size: nil, modified: nil)
        }
        let parts = identifier.rawValue.components(separatedBy: "|")
        if parts.count == 2, parts[0] == "A" {
            guard archiveNames().contains(parts[1]) else { throw NSFileProviderError(.noSuchItem) }
            return archiveItem(parts[1])
        }
        if parts.count >= 3, parts[0] == "E" {
            let archive = parts[1]
            let path = parts[2...].joined(separator: "|")
            let listing = try listing(for: archive)
            if let file = listing.files[path] {
                return entryItem(archive: archive, path: path, file: file)
            }
            if listing.directories.contains(path) {
                return entryItem(archive: archive, path: path, file: nil)
            }
        }
        throw NSFileProviderError(.noSuchItem)
    }

    static func children(of container: NSFileProviderItemIdentifier) throws -> [NSFileProviderItem] {
        if container == .rootContainer {
            return archiveNames().map(archiveItem)
        }
        let parts = container.rawValue.components(separatedBy: "|")
        let archive: String
        let folderPath: String
        if parts.count == 2, parts[0] == "A" {
            archive = parts[1]
            folderPath = ""
        } else if parts.count >= 3, parts[0] == "E" {
            archive = parts[1]
            folderPath = parts[2...].joined(separator: "|")
        } else {
            throw NSFileProviderError(.noSuchItem)
        }

        let listing = try listing(for: archive)
        var result: [NSFileProviderItem] = []
        for directory in listing.directories where (directory as NSString).deletingLastPathComponent == folderPath {
            result.append(entryItem(archive: archive, path: directory, file: nil))
        }
        for (path, file) in listing.files where (path as NSString).deletingLastPathComponent == folderPath {
            result.append(entryItem(archive: archive, path: path, file: file))
        }
        return result
    }

    /// Extracts one file for the Files app to open.
    static func extract(_ identifier: NSFileProviderItemIdentifier) throws -> (URL, NSFileProviderItem) {
        let parts = identifier.rawValue.components(separatedBy: "|")
        guard parts.count >= 3, parts[0] == "E" else { throw NSFileProviderError(.noSuchItem) }
        let archive = parts[1]
        let path = parts[2...].joined(separator: "|")
        let listing = try listing(for: archive)
        guard let file = listing.files[path] else { throw NSFileProviderError(.noSuchItem) }
        let url = try ArchiveEngine.previewFile(listing.source, password: nil, item: file, summary: listing.summary)
        return (url, entryItem(archive: archive, path: path, file: file))
    }

    private static func archiveItem(_ name: String) -> NSFileProviderItem {
        ArchiveItemFP(identifier: archiveIdentifier(name), parent: .rootContainer, filename: name,
                      isFolder: true, size: nil, modified: nil)
    }

    private static func entryItem(archive: String, path: String, file: ArchiveItem?) -> NSFileProviderItem {
        let parentPath = (path as NSString).deletingLastPathComponent
        let parent = parentPath.isEmpty ? archiveIdentifier(archive) : entryIdentifier(archive, parentPath)
        return ArchiveItemFP(
            identifier: entryIdentifier(archive, path),
            parent: parent,
            filename: (path as NSString).lastPathComponent,
            isFolder: file == nil,
            size: file?.size.map { Int64(clamping: $0) },
            modified: file?.modified
        )
    }
}

/// One read-only item in the Files app.
final class ArchiveItemFP: NSObject, NSFileProviderItem {
    let itemIdentifier: NSFileProviderItemIdentifier
    let parentItemIdentifier: NSFileProviderItemIdentifier
    let filename: String
    let isFolder: Bool
    let size: Int64?
    let modified: Date?

    init(identifier: NSFileProviderItemIdentifier, parent: NSFileProviderItemIdentifier,
         filename: String, isFolder: Bool, size: Int64?, modified: Date?) {
        self.itemIdentifier = identifier
        self.parentItemIdentifier = parent
        self.filename = filename
        self.isFolder = isFolder
        self.size = size
        self.modified = modified
        super.init()
    }

    var contentType: UTType {
        if isFolder { return .folder }
        return UTType(filenameExtension: (filename as NSString).pathExtension) ?? .data
    }

    var capabilities: NSFileProviderItemCapabilities {
        isFolder ? [.allowsReading, .allowsContentEnumerating] : [.allowsReading]
    }

    var itemVersion: NSFileProviderItemVersion {
        NSFileProviderItemVersion(contentVersion: Data("1".utf8), metadataVersion: Data("1".utf8))
    }

    var documentSize: NSNumber? {
        size.map { NSNumber(value: $0) }
    }

    var contentModificationDate: Date? {
        modified
    }
}
