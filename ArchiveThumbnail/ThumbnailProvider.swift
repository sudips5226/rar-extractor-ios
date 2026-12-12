import UIKit
import QuickLookThumbnailing

/// Shows a comic's cover as its icon in the Files app (.cbr / .cbz / .cb7).
final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        do {
            let source = try ArchiveImporter.makeSource(from: [request.fileURL])
            defer { source.discard() }

            let longSide = max(request.maximumSize.width, request.maximumSize.height) * request.scale
            guard let image = try ImageDownsampler.cover(of: source, maxPixels: Int(longSide)) else {
                handler(nil, nil)
                return
            }

            // Fit the cover inside the requested size, keeping its shape.
            let ratio = min(request.maximumSize.width / image.size.width, request.maximumSize.height / image.size.height)
            let size = CGSize(width: max(1, image.size.width * ratio), height: max(1, image.size.height * ratio))
            handler(QLThumbnailReply(contextSize: size, currentContextDrawing: {
                image.draw(in: CGRect(origin: .zero, size: size))
                return true
            }), nil)
        } catch {
            handler(nil, error)
        }
    }
}
