import UIKit
import ImageIO

enum ImageDownsampler {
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
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }

    /// The first page of an image-heavy archive (comic cover), small enough for a thumbnail.
    static func cover(of source: ArchiveSource, password: String? = nil, maxPixels: Int) throws -> UIImage? {
        let summary = try ArchiveEngine.open(source, password: password)
        guard let first = summary.imagePages.first else { return nil }
        let data = try ArchiveEngine.data(source, password: password, id: first.id)
        return image(from: data, maxPixels: maxPixels)
    }
}
