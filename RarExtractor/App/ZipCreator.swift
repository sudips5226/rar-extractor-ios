import Foundation
import ZIPFoundation
import ArchiveKit

/// Compresses a file or folder into a .zip next to it.
enum ZipCreator {
    /// "Photos" → "Photos.zip", "notes.txt" → "notes.zip" (or "notes 2.zip" if taken).
    static func zip(_ item: URL) throws -> URL {
        let base = item.isDirectory ? item.lastPathComponent : item.deletingPathExtension().lastPathComponent
        let target = ExtractionStore.uniqueURL(for: base + ".zip", in: item.deletingLastPathComponent())
        try FileManager().zipItem(at: item, to: target, shouldKeepParent: true, compressionMethod: .deflate)
        return target
    }

    /// "Photos" → "Photos.7z" (LZMA2, usually much smaller than ZIP).
    static func sevenZip(_ item: URL) throws -> URL {
        let target = ExtractionStore.uniqueURL(for: baseName(item) + ".7z", in: item.deletingLastPathComponent())
        try LibArchive.create(.sevenZip, from: item, to: target)
        return target
    }

    /// "Photos" → "Photos.tar.gz".
    static func tarGz(_ item: URL) throws -> URL {
        let target = ExtractionStore.uniqueURL(for: baseName(item) + ".tar.gz", in: item.deletingLastPathComponent())
        try LibArchive.create(.tarGz, from: item, to: target)
        return target
    }

    private static func baseName(_ item: URL) -> String {
        item.isDirectory ? item.lastPathComponent : item.deletingPathExtension().lastPathComponent
    }
}
