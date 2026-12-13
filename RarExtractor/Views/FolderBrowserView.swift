import SwiftUI
import QuickLook
import UniformTypeIdentifiers

/// Browses a folder of extracted files. Tap to preview (or open, if it's an
/// archive), long-press for more, swipe to delete, drag files in and out.
struct FolderBrowserView: View {
    let folder: URL
    var title: String?

    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @State private var contents: [URL] = []
    @State private var previewURL: URL?
    @State private var mediaURL: URL?
    @State private var textURL: URL?
    @State private var query = ""
    @State private var busyMessage: String?
    @State private var errorMessage: String?
    @State private var dropTargeted = false
    @State private var passwordTarget: URL?
    @State private var zipPassword = ""

    private var isVault: Bool { VaultStore.contains(folder) }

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
                row(for: url)
                    .onDrag {
                        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider()
                        provider.suggestedName = url.lastPathComponent
                        return provider
                    }
            }
            .onDelete(perform: delete)
        }
        .overlay {
            if contents.isEmpty {
                ContentUnavailableView {
                    Label(isVault ? "Vault Is Empty" : "Empty Folder", systemImage: isVault ? "lock.shield" : "folder")
                } description: {
                    Text(isVault
                         ? "Long-press files or folders elsewhere and choose Move to Vault."
                         : "Drop files here to add them.")
                }
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: query)
            }
            if let busyMessage {
                ProgressView(busyMessage)
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.item], isTargeted: $dropTargeted) { providers in
            DropHelper.loadFiles(from: providers, into: folder) { _ in reload() }
            return true
        }
        .searchable(text: $query, prompt: "Search this folder")
        .navigationTitle(title ?? folder.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if !isVault {
                        Button("Open in Files", systemImage: "folder") { openInFilesApp() }
                    }
                    ShareLink(item: folder) { Label("Share Folder", systemImage: "square.and.arrow.up") }
                    Button("Compress Folder to ZIP", systemImage: "doc.zipper") { compress(folder) }
                    if ZipCreator.canCreate7zAndTar {
                        Button("Compress Folder to 7z", systemImage: "doc.zipper") { compress(folder, as: .sevenZip) }
                    }
                    Button("Save Photos & Videos to Photos", systemImage: "photo.on.rectangle") { saveToPhotos(folder) }
                    Button("Compress with Password…", systemImage: "lock.doc") { askPassword(for: folder) }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .quickLookPreview($previewURL, in: previewableFiles)
        .sheet(item: Binding(get: { mediaURL.map(MediaItem.init) }, set: { mediaURL = $0?.url })) { item in
            MediaPlayerView(url: item.url)
                .ignoresSafeArea()
        }
        .sheet(item: Binding(get: { textURL.map(MediaItem.init) }, set: { textURL = $0?.url })) { item in
            TextViewerView(url: item.url)
        }
        .alert("Password for the ZIP",
               isPresented: Binding(get: { passwordTarget != nil }, set: { if !$0 { passwordTarget = nil } })) {
            SecureField("Password", text: $zipPassword)
            Button("Cancel", role: .cancel) { zipPassword = "" }
            Button("Create") {
                if let target = passwordTarget { compressWithPassword(target, password: zipPassword) }
                zipPassword = ""
            }
        } message: {
            Text("Creates an AES-256 encrypted ZIP. Anyone opening it will need this password.")
        }
        .alert("Something Went Wrong",
               isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? String(localized: ""))
        }
        .onAppear(perform: reload)
        .onChange(of: router.refreshToken) { _, _ in reload() }
    }

    @ViewBuilder
    private func row(for url: URL) -> some View {
        if url.isDirectory {
            NavigationLink {
                FolderBrowserView(folder: url)
            } label: {
                FileRow(url: url)
            }
            .contextMenu { menu(for: url) }
        } else {
            Button {
                open(url)
            } label: {
                FileRow(url: url)
            }
            .tint(.primary)
            .contextMenu { menu(for: url) }
        }
    }

    @ViewBuilder
    private func menu(for url: URL) -> some View {
        ShareLink(item: url)
        if !url.isDirectory {
            Button("Preview", systemImage: "eye") { previewURL = url }
        }
        if ArchiveExtensions.isArchive(url) {
            Button("Open Archive", systemImage: "archivebox") { router.open([url]) }
            if supportsMultipleWindows {
                Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                    openWindow(id: "archive", value: url)
                }
            }
        }
        if url.isDirectory || PhotoSaver.canSave(url) {
            Button(url.isDirectory ? "Save Photos & Videos to Photos" : "Save to Photos", systemImage: "photo.badge.plus") {
                saveToPhotos(url)
            }
        }
        Menu("Compress", systemImage: "doc.zipper") {
            Button("ZIP") { compress(url) }
            Button("ZIP with Password…") { askPassword(for: url) }
            if ZipCreator.canCreate7zAndTar {
                Button("7z (smaller)") { compress(url, as: .sevenZip) }
                Button("TAR.GZ") { compress(url, as: .tarGz) }
            }
        }
        if isVault {
            Button("Move Out of Vault", systemImage: "lock.open") { moveOutOfVault(url) }
        } else {
            Button("Move to Vault", systemImage: "lock.shield") { moveToVault(url) }
        }
    }

    private func open(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if ArchiveExtensions.isArchive(url) {
            router.open([url])
        } else if FileKinds.mediaExtensions.contains(ext) {
            mediaURL = url
        } else if TextViewerView.canShow(url) {
            textURL = url
        } else {
            previewURL = url
        }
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
        router.refresh()
        SpotlightIndexer.reindexAll()
    }

    private func moveToVault(_ url: URL) {
        do { try VaultStore.moveIn(url) } catch { errorMessage = error.localizedDescription }
        reload()
        router.refresh()
    }

    private func moveOutOfVault(_ url: URL) {
        do { try VaultStore.moveOut(url) } catch { errorMessage = error.localizedDescription }
        reload()
        router.refresh()
    }

    private func saveToPhotos(_ url: URL) {
        busyMessage = String(localized: "Saving to Photos…")
        Task {
            let files = await Task.detached { PhotoSaver.mediaFiles(in: url) }.value
            do {
                if files.isEmpty {
                    errorMessage = String(localized: "There are no photos or videos here.")
                } else {
                    let saved = try await PhotoSaver.save(files)
                    if saved < files.count {
                        errorMessage = String(localized: "Saved \(saved) of \(files.count). Photos didn't accept the rest.")
                    }
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            busyMessage = nil
        }
    }

    private func askPassword(for url: URL) {
        zipPassword = ""
        passwordTarget = url
    }

    enum CompressFormat { case zip, sevenZip, tarGz }

    private func compress(_ url: URL, as format: CompressFormat = .zip) {
        busyMessage = String(localized: "Compressing…")
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated) { () -> URL in
                    switch format {
                    case .zip: return try ZipCreator.zip(url)
                    case .sevenZip: return try ZipCreator.sevenZip(url)
                    case .tarGz: return try ZipCreator.tarGz(url)
                    }
                }.value
            } catch {
                errorMessage = String(localized: "Couldn't create the ZIP: \(error.localizedDescription)")
            }
            busyMessage = nil
            reload()
        }
    }

    private func compressWithPassword(_ url: URL, password: String) {
        guard !password.isEmpty else { return }
        busyMessage = String(localized: "Encrypting…")
        let base = url.isDirectory ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        let target = ExtractionStore.uniqueURL(for: base + ".zip", in: url.deletingLastPathComponent())
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try SecureZipWriter.create(from: url, to: target, password: password)
                }.value
            } catch {
                errorMessage = String(localized: "Couldn't create the ZIP: \(error.localizedDescription)")
            }
            busyMessage = nil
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

struct MediaItem: Identifiable {
    let url: URL
    var id: URL { url }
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
        .accessibilityElement(children: .combine)
        .accessibilityHint(url.isDirectory ? Text("Opens the folder") : Text("Opens the file"))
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
        case "mp3", "m4a", "wav", "flac", "aac", "ogg", "aiff", "caf": return "music.note"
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
