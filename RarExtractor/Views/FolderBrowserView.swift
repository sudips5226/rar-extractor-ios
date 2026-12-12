import SwiftUI
import QuickLook

/// Browses extracted files. Tap a file to preview it (or open it, if it's
/// another archive), long-press for Share / Compress, swipe to delete.
struct FolderBrowserView: View {
    let folder: URL

    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var contents: [URL] = []
    @State private var previewURL: URL?
    @State private var query = ""
    @State private var compressing = false
    @State private var errorMessage: String?

    private var filtered: [URL] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return contents }
        return contents.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(trimmed) }
    }

    private var previewableFiles: [URL] {
        filtered.filter { !$0.isDirectory }
    }

    var body: some View {
        List {
            ForEach(filtered, id: \.self) { url in
                if url.isDirectory {
                    NavigationLink {
                        FolderBrowserView(folder: url)
                    } label: {
                        FileRow(url: url)
                    }
                    .contextMenu { menu(for: url) }
                } else {
                    Button {
                        if ArchiveExtensions.isArchive(url) {
                            router.open([url])
                        } else {
                            previewURL = url
                        }
                    } label: {
                        FileRow(url: url)
                    }
                    .tint(.primary)
                    .contextMenu { menu(for: url) }
                }
            }
            .onDelete(perform: delete)
        }
        .overlay {
            if contents.isEmpty {
                ContentUnavailableView("Empty Folder", systemImage: "folder")
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: query)
            }
            if compressing {
                ProgressView("Compressing…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .searchable(text: $query, prompt: "Search this folder")
        .navigationTitle(folder.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Open in Files", systemImage: "folder") { openInFilesApp() }
                    ShareLink(item: folder) { Label("Share Folder", systemImage: "square.and.arrow.up") }
                    Button("Compress Folder to ZIP", systemImage: "doc.zipper") { compress(folder) }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .quickLookPreview($previewURL, in: previewableFiles)
        .alert("Something Went Wrong",
               isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear(perform: reload)
    }

    @ViewBuilder
    private func menu(for url: URL) -> some View {
        ShareLink(item: url)
        if !url.isDirectory {
            Button("Preview", systemImage: "eye") { previewURL = url }
        }
        if ArchiveExtensions.isArchive(url) {
            Button("Open Archive", systemImage: "archivebox") { router.open([url]) }
        }
        Button("Compress to ZIP", systemImage: "doc.zipper") { compress(url) }
    }

    private func reload() {
        contents = ExtractionStore.contents(of: folder)
    }

    private func delete(at offsets: IndexSet) {
        let items = filtered
        for index in offsets {
            try? FileManager.default.removeItem(at: items[index])
        }
        reload()
    }

    private func compress(_ url: URL) {
        compressing = true
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated) { try ZipCreator.zip(url) }.value
            } catch {
                errorMessage = "Couldn't create the ZIP: \(error.localizedDescription)"
            }
            compressing = false
            reload()
        }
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
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "bmp", "tif", "tiff", "avif": return "photo"
        case "mp4", "mov", "m4v", "mkv", "avi", "webm": return "film"
        case "mp3", "m4a", "wav", "flac", "aac", "ogg": return "music.note"
        case "pdf": return "doc.richtext"
        case "txt", "md", "rtf", "log", "csv", "json", "xml": return "doc.text"
        case "doc", "docx", "pages": return "doc.fill"
        case "xls", "xlsx", "numbers": return "tablecells"
        case "ppt", "pptx", "key": return "rectangle.on.rectangle"
        case "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz": return "archivebox"
        case "epub", "cbz", "cbr", "cb7", "cbt": return "book"
        case "html", "htm", "swift", "js", "py", "css": return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
        }
    }
}
