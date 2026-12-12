import SwiftUI
import QuickLook

/// Browses extracted files. Tap a file to preview it (photos, videos, PDFs,
/// documents…), long-press to share, swipe to delete.
struct FolderBrowserView: View {
    let folder: URL

    @State private var contents: [URL] = []
    @State private var previewURL: URL?
    @Environment(\.openURL) private var openURL

    private var previewableFiles: [URL] {
        contents.filter { !$0.isDirectory }
    }

    var body: some View {
        List {
            ForEach(contents, id: \.self) { url in
                if url.isDirectory {
                    NavigationLink {
                        FolderBrowserView(folder: url)
                    } label: {
                        FileRow(url: url)
                    }
                } else {
                    Button {
                        previewURL = url
                    } label: {
                        FileRow(url: url)
                    }
                    .tint(.primary)
                    .contextMenu {
                        ShareLink(item: url)
                        Button("Preview", systemImage: "eye") { previewURL = url }
                    }
                }
            }
            .onDelete(perform: delete)
        }
        .overlay {
            if contents.isEmpty {
                ContentUnavailableView("Empty Folder", systemImage: "folder")
            }
        }
        .navigationTitle(folder.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Open in Files", systemImage: "folder.badge.gearshape") {
                    openInFilesApp()
                }
            }
        }
        .quickLookPreview($previewURL, in: previewableFiles)
        .onAppear(perform: reload)
    }

    private func reload() {
        contents = ExtractionStore.contents(of: folder)
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            try? FileManager.default.removeItem(at: contents[index])
        }
        reload()
    }

    /// Jumps to this folder in Apple's Files app (uses the shareddocuments:// scheme).
    private func openInFilesApp() {
        if let url = ExtractionStore.filesAppLink(for: folder) {
            openURL(url)
        }
    }
}

/// A row for a file or folder on disk.
struct FileRow: View {
    let url: URL

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: url.isDirectory ? "folder.fill" : FileIcon.symbol(for: url.lastPathComponent))
                .font(.title3)
                .foregroundStyle(url.isDirectory ? Color.accentColor : Color.secondary)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        var parts: [String] = []
        if !url.isDirectory {
            parts.append(ByteCountFormatter.string(fromByteCount: url.fileSize, countStyle: .file))
        }
        if let date = url.modificationDate {
            parts.append(date.formatted(date: .abbreviated, time: .shortened))
        }
        return parts.joined(separator: " · ")
    }
}

/// SF Symbol for a file based on its extension.
enum FileIcon {
    static func symbol(for fileName: String) -> String {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "gif", "webp", "bmp", "tiff": return "photo"
        case "mp4", "mov", "m4v", "mkv", "avi", "webm": return "film"
        case "mp3", "m4a", "wav", "flac", "aac", "ogg": return "music.note"
        case "pdf": return "doc.richtext"
        case "txt", "md", "rtf", "log", "csv", "json", "xml": return "doc.text"
        case "doc", "docx", "pages": return "doc.fill"
        case "xls", "xlsx", "numbers": return "tablecells"
        case "ppt", "pptx", "key": return "rectangle.on.rectangle"
        case "zip", "rar", "7z", "tar", "gz": return "archivebox"
        case "epub", "cbz", "cbr": return "book"
        case "html", "htm", "swift", "js", "py", "css": return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
        }
    }
}
