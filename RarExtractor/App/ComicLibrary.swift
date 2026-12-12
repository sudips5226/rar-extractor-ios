import UIKit

/// Comics kept in Files › On My iPhone › RAR Extractor › Comics, with covers and reading progress.
enum ComicLibrary {
    static var folder: URL {
        let folder = ExtractionStore.documents.appendingPathComponent("Comics", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static var coverCache: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = caches.appendingPathComponent("Covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func comics() -> [URL] {
        ExtractionStore.contents(of: folder).filter { !$0.isDirectory && ArchiveExtensions.isArchive($0) }
    }

    static func contains(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path)
    }

    /// Copies an opened archive into the library as .cbr / .cbz / .cb7.
    @discardableResult
    static func add(_ source: ArchiveSource) throws -> URL {
        let ext: String
        switch source.format {
        case .rar: ext = "cbr"
        case .zip: ext = "cbz"
        case .sevenZip: ext = "cb7"
        case .tar: ext = "cbt"
        default: ext = source.format.localExtension
        }
        let target = ExtractionStore.uniqueURL(for: "\(PathSanitizer.folderName(from: source.displayName)).\(ext)", in: folder)
        try FileManager.default.copyItem(at: source.mainURL, to: target)
        return target
    }

    // MARK: - Reading progress

    /// Key for remembering the page: name + size, so it survives moves and renames of the copy.
    static func progressKey(name: String, size: Int64) -> String {
        "comic.progress.\(name).\(size)"
    }

    static func savedPage(for key: String) -> Int {
        UserDefaults.standard.integer(forKey: key)
    }

    static func save(page: Int, for key: String) {
        UserDefaults.standard.set(page, forKey: key)
    }

    // MARK: - Covers

    private static func coverURL(for comic: URL) -> URL {
        let key = "\(comic.lastPathComponent)-\(comic.fileSize)"
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? UUID().uuidString
        return coverCache.appendingPathComponent(String(key.prefix(180)) + ".jpg")
    }

    /// Returns the cached cover, making it the first time (slow; call off the main thread).
    static func cover(for comic: URL) -> UIImage? {
        let cached = coverURL(for: comic)
        if let image = UIImage(contentsOfFile: cached.path) { return image }
        guard let source = try? ArchiveImporter.makeSource(from: [comic]) else { return nil }
        defer { source.discard() }
        guard let image = try? ImageDownsampler.cover(of: source, maxPixels: 600) else { return nil }
        if let jpeg = image.jpegData(compressionQuality: 0.8) { try? jpeg.write(to: cached) }
        return image
    }
}
