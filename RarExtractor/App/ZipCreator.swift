import Foundation
import ZIPFoundation

/// Compresses a file or folder into a .zip next to it.
enum ZipCreator {
    /// "Photos" → "Photos.zip", "notes.txt" → "notes.zip" (or "notes 2.zip" if taken).
    static func zip(_ item: URL) throws -> URL {
        let base = item.isDirectory ? item.lastPathComponent : item.deletingPathExtension().lastPathComponent
        let target = ExtractionStore.uniqueURL(for: base + ".zip", in: item.deletingLastPathComponent())
        try FileManager().zipItem(at: item, to: target, shouldKeepParent: true, compressionMethod: .deflate)
        return target
    }
}
