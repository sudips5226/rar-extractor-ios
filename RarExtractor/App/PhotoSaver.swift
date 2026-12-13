import Foundation
import Photos

/// Saves extracted pictures and videos to the Photos app.
enum PhotoSaver {
    static let photoExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "bmp", "webp", "dng", "avif"]
    static let videoExtensions: Set<String> = ["mp4", "m4v", "mov", "3gp"]

    static func canSave(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return photoExtensions.contains(ext) || videoExtensions.contains(ext)
    }

    /// All photos and videos in a folder (and its subfolders).
    static func mediaFiles(in folder: URL) -> [URL] {
        guard folder.isDirectory else { return canSave(folder) ? [folder] : [] }
        let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                    options: [.skipsHiddenFiles])
        var result: [URL] = []
        while let url = walker?.nextObject() as? URL {
            if canSave(url) { result.append(url) }
        }
        return result.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    enum Failure: LocalizedError {
        case notAllowed
        var errorDescription: String? {
            "RAR Extractor isn't allowed to add to your Photos. Turn it on in Settings › RAR Extractor › Photos."
        }
    }

    /// Returns how many were saved. Files Photos doesn't accept are skipped.
    static func save(_ urls: [URL]) async throws -> Int {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw Failure.notAllowed }

        var saved = 0
        for url in urls {
            let isVideo = videoExtensions.contains(url.pathExtension.lowercased())
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = url.lastPathComponent
                    request.addResource(with: isVideo ? .video : .photo, fileURL: url, options: options)
                }
                saved += 1
            } catch {
                continue   // e.g. a format Photos doesn't support
            }
        }
        return saved
    }
}
