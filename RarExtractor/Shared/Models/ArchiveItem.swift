import Foundation

/// One file or folder inside an archive, as shown in the UI.
struct ArchiveItem: Identifiable, Hashable, Sendable {
    /// The raw entry name exactly as stored in the archive (used to find the entry again).
    let id: String
    /// A cleaned-up, safe relative path ("Photos/2024/img.jpg").
    let path: String
    /// Uncompressed size, or nil when the format doesn't say up front (e.g. .gz).
    let size: UInt64?
    let isDirectory: Bool
    let isEncrypted: Bool
    let modified: Date?

    var name: String { (path as NSString).lastPathComponent }

    var parentPath: String { (path as NSString).deletingLastPathComponent }

    var fileExtension: String { (name as NSString).pathExtension.lowercased() }

    var formattedSize: String {
        guard let size else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(clamping: size), countStyle: .file)
    }

    var isImage: Bool { FileKinds.imageExtensions.contains(fileExtension) }

    /// Audio or video the built-in player can play.
    var isMedia: Bool { FileKinds.mediaExtensions.contains(fileExtension) }
}

/// Everything we learned from opening an archive.
struct ArchiveSummary: Sendable {
    let format: ArchiveFormat
    let items: [ArchiveItem]
    let comment: String?
    let isMultiVolume: Bool
    /// Some parts of a multi-part archive haven't been added yet.
    let missingParts: Bool
    /// True when file contents are encrypted and no password has been supplied yet.
    let needsPassword: Bool
    /// Opened with the older in-memory engine because libarchive couldn't read it.
    var usesFallbackEngine: Bool = false

    var files: [ArchiveItem] { items.filter { !$0.isDirectory } }
    var fileCount: Int { files.count }
    var totalSize: UInt64 { files.reduce(0) { $0 + ($1.size ?? 0) } }

    var formattedTotalSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: totalSize), countStyle: .file)
    }

    /// Image files in reading order, for the comic / gallery reader.
    var imagePages: [ArchiveItem] {
        files.filter(\.isImage)
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Looks like a comic book or photo set: mostly images.
    var looksLikeComic: Bool {
        let pages = imagePages.count
        return pages >= 3 && Double(pages) / Double(max(fileCount, 1)) >= 0.7
    }
}

enum ArchiveError: LocalizedError, Equatable {
    case passwordRequired
    case wrongPassword
    case cancelled
    case missingParts
    case notAnArchive
    case unsupported(String)
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .passwordRequired: return String(localized: "This archive is password protected.")
        case .wrongPassword: return String(localized: "That password didn't work. Try again.")
        case .cancelled: return String(localized: "Extraction cancelled.")
        case .missingParts: return String(localized: "A part of this multi-part archive is missing. Add all the parts (part1, part2…) and try again.")
        case .notAnArchive: return String(localized: "This doesn't look like an archive this app can open.")
        case .unsupported(let detail): return detail
        case .unreadable(let detail): return String(localized: "The archive couldn't be read. \(detail)")
        }
    }
}

enum FileKinds {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff", "avif"]
    static let mediaExtensions: Set<String> = ["mp4", "m4v", "mov", "mp3", "m4a", "aac", "wav", "aiff", "aif", "caf", "flac"]
    static let comicExtensions: Set<String> = ["cbr", "cbz", "cb7", "cbt"]
}
