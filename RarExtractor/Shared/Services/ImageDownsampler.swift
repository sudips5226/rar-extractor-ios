import UIKit
import ImageIO

enum ImageDownsampler {
    /// A cover image bigger than this isn't loaded for icons and Quick Look: the file is read into
    /// memory whole, and the extensions that draw them get far less memory than the app.
    static let maxCoverEntryBytes: UInt64 = 50_000_000

    /// Decodes at (at most) `maxPixels` on the long side instead of full size,
    /// so huge scans don't use hundreds of MB of memory.
    static func image(from data: Data, maxPixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixels, 64),
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            // Decoding at full size is a last resort, and only for small files: a huge scan decoded
            // whole can use hundreds of MB, more than the preview and thumbnail extensions are allowed.
            return data.count <= 20_000_000 ? UIImage(data: data) : nil
        }
        return UIImage(cgImage: cgImage)
    }

    /// The first page of an image-heavy archive (comic cover), small enough for a thumbnail.
    static func cover(of source: ArchiveSource, password: String? = nil, maxPixels: Int) throws -> UIImage? {
        let summary = try ArchiveEngine.open(source, password: password)
        guard let first = summary.imagePages.first, (first.size ?? 0) <= maxCoverEntryBytes else { return nil }
        let data = try ArchiveEngine.data(source, password: password, id: first.id)
        return image(from: data, maxPixels: maxPixels)
    }
}
