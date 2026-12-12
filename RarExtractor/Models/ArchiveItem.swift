import Foundation

/// One file or folder inside a RAR archive, as shown in the UI.
struct ArchiveItem: Identifiable, Hashable, Sendable {
    /// The raw entry name exactly as stored in the archive (used to find the entry again).
    let id: String
    /// A cleaned-up, safe relative path ("Photos/2024/img.jpg").
    let path: String
    let size: UInt64
    let compressedSize: UInt64
    let isDirectory: Bool
    let isEncrypted: Bool
    let modified: Date

    var name: String { (path as NSString).lastPathComponent }

    var parentPath: String {
        let parent = (path as NSString).deletingLastPathComponent
        return parent.isEmpty ? "" : parent
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: size), countStyle: .file)
    }
}

/// Everything we learned from opening an archive.
struct ArchiveSummary: Sendable {
    let items: [ArchiveItem]
    let comment: String?
    let isMultiVolume: Bool
    /// True when file contents are encrypted and no password has been supplied yet.
    let needsPassword: Bool

    var fileCount: Int { items.filter { !$0.isDirectory }.count }
    var totalSize: UInt64 { items.filter { !$0.isDirectory }.reduce(0) { $0 + $1.size } }

    var formattedTotalSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: totalSize), countStyle: .file)
    }
}

enum RarError: LocalizedError, Equatable {
    case passwordRequired
    case wrongPassword
    case cancelled
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .passwordRequired: return "This archive is password protected."
        case .wrongPassword: return "That password didn't work. Try again."
        case .cancelled: return "Extraction cancelled."
        case .unreadable(let detail): return "The archive couldn't be read. \(detail)"
        }
    }
}
