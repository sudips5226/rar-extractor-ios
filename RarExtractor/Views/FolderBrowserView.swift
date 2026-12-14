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
    @State private var passwordTarget: [URL]?
    @State private var isSelecting = false
    @State private var selection = Set<URL>()
    @State private var confirmDeleteSelection = false
    @State private var zipPassword = ""
    @State private var infoMessage: String?
    @State private var renameTarget: URL?
    @State private var renameText = ""
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var download: CloudDownload.Status?
    @State private var downloadTracker: CloudDownload?
    @State private var compressJob: CompressJob?

    /// A compression in progress: what the progress card shows.
    struct CompressJob {
        var title: String
        var progress: Double = 0
        var file = ""
        let inBackground: Bool
        let control: CompressionControl
    }

    private var isVault: Bool { VaultStore.contains(folder) }
    /// Google Drive, OneDrive, iCloud Drive… rather than the app's own folder.
    private var isExternal: Bool { !ExtractionStore.isInsideApp(folder) }

    private var filtered: [URL] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return contents }
        return contents.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(trimmed) }
    }

    private var previewableFiles: [URL] {
        filtered.filter { !$0.isDirectory }
    }

    var body: some View {
        withAlerts(screen)
            .onAppear(perform: reload)
            .onChange(of: router.refreshToken) { _, _ in reload() }
    }

    /// The list with its overlays, toolbar and sheets (split up to keep the
    /// Swift type-checker fast).
    private var screen: some View {
        listWithOverlays
            .refreshable { reload() }
            .searchable(text: $query, prompt: "Search this folder")
            .navigationTitle(title ?? folder.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .modifier(FolderQuickLook(previewURL: $previewURL, files: previewableFiles, useList: !isExternal))
            .sheet(item: Binding(get: { mediaURL.map(MediaItem.init) }, set: { mediaURL = $0?.url })) { item in
                MediaPlayerView(url: item.url)
                    .ignoresSafeArea()
            }
            .sheet(item: Binding(get: { textURL.map(MediaItem.init) }, set: { textURL = $0?.url })) { item in
                TextViewerView(url: item.url)
            }
    }

    private var listWithOverlays: some View {
        List(selection: $selection) {
            ForEach(filtered, id: \.self) { url in
                Group {
                    if isSelecting {
                        FileRow(url: url)   // plain rows so a tap ticks instead of opening
                    } else {
                        row(for: url)
                    }
                }
                    .onDrag {
                        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider()
                        provider.suggestedName = url.lastPathComponent
                        return provider
                    }
            }
            .onDelete(perform: delete)
        }
        .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
        .overlay { stateOverlay }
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
    }

    @ViewBuilder
    private var stateOverlay: some View {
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
            if let download {
                CloudDownloadView(status: download) { downloadTracker?.cancel() }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .padding()
            } else if let compressJob {
                compressCard(compressJob)
            } else if let busyMessage {
                ProgressView(busyMessage)
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
            ToolbarItem(placement: .topBarTrailing) {
                if !contents.isEmpty {
                    Button(isSelecting ? "Done" : "Select") {
                        withAnimation {
                            isSelecting.toggle()
                            selection.removeAll()
                        }
                    }
                    .fontWeight(isSelecting ? .semibold : .regular)
                }
            }
            if isSelecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(selection.count == filtered.count ? "Deselect All" : "Select All") {
                        if selection.count == filtered.count {
                            selection.removeAll()
                        } else {
                            selection = Set(filtered)
                        }
                    }
                    Spacer()
                    Text("\(selection.count) selected")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Menu {
                        Button("ZIP", systemImage: "doc.zipper") { compress(selectedItems) }
                        if ZipCreator.canCreate7zAndTar {
                            Button("7z (smaller)", systemImage: "doc.zipper") { compress(selectedItems, as: .sevenZip) }
                            Button("TAR.GZ", systemImage: "doc.zipper") { compress(selectedItems, as: .tarGz) }
                        }
                        Button("ZIP with Password…", systemImage: "lock.doc") { askPassword(for: selectedItems) }
                    } label: {
                        Label("Compress", systemImage: "doc.zipper")
                    }
                    .disabled(selection.isEmpty)
                    ShareLink(items: selectedItems) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .disabled(selection.isEmpty)
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        confirmDeleteSelection = true
                    }
                    .disabled(selection.isEmpty)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("New Folder", systemImage: "folder.badge.plus") {
                        newFolderName = String(localized: "New Folder")
                        showNewFolder = true
                    }
                    if !isVault && !isExternal {
                        Button("Open in Files", systemImage: "folder") { openInFilesApp() }
                    }
                    ShareLink(item: folder) { Label("Share Folder", systemImage: "square.and.arrow.up") }
                    Button("Compress Folder to ZIP", systemImage: "doc.zipper") { compress([folder]) }
                    if ZipCreator.canCreate7zAndTar {
                        Button("Compress Folder to 7z", systemImage: "doc.zipper") { compress([folder], as: .sevenZip) }
                    }
                    Button("Save Photos & Videos to Photos", systemImage: "photo.on.rectangle") { saveToPhotos(folder) }
                    Button("Compress with Password…", systemImage: "lock.doc") { askPassword(for: [folder]) }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
    }

    /// Selected items in the order they're listed.
    private var selectedItems: [URL] {
        filtered.filter { selection.contains($0) }
    }

    private func withAlerts(_ content: some View) -> some View {
        content
        .confirmationDialog("Delete \(selection.count) items?", isPresented: $confirmDeleteSelection, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                deleteItems(selectedItems)
                selection.removeAll()
                isSelecting = false
            }
        } message: {
            Text(isExternal ? "They'll be deleted from the cloud too." : "This can't be undone.")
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
        .alert("Archive Created",
               isPresented: Binding(get: { infoMessage != nil }, set: { if !$0 { infoMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(infoMessage ?? "")
        }
        .alert("Rename",
               isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                if let target = renameTarget { rename(target, to: renameText) }
            }
        }
        .alert("New Folder", isPresented: $showNewFolder) {
            TextField("Name", text: $newFolderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") { makeFolder(named: newFolderName) }
        }
        .alert("Something Went Wrong",
               isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? String(localized: ""))
        }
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
        Button("Rename…", systemImage: "pencil") {
            renameText = url.lastPathComponent
            renameTarget = url
        }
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
            Button("ZIP") { compress([url]) }
            Button("ZIP with Password…") { askPassword(for: [url]) }
            if ZipCreator.canCreate7zAndTar {
                Button("7z (smaller)") { compress([url], as: .sevenZip) }
                Button("TAR.GZ") { compress([url], as: .tarGz) }
            }
        }
        if isVault {
            Button("Move Out of Vault", systemImage: "lock.open") { moveOutOfVault(url) }
        } else if !isExternal {
            Button("Move to Vault", systemImage: "lock.shield") { moveToVault(url) }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { deleteItems([url]) }
    }

    private func open(_ url: URL) {
        if ArchiveExtensions.isArchive(url) {
            router.open([url])   // the archive screen shows its own download progress
        } else if isExternal {
            openFromCloud(url)
        } else {
            show(url)
        }
    }

    private func show(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if FileKinds.mediaExtensions.contains(ext) {
            mediaURL = url
        } else if TextViewerView.canShow(url) {
            textURL = url
        } else {
            previewURL = url
        }
    }

    /// Files in Google Drive / OneDrive may not be on the phone yet: fetch a
    /// copy (showing the download screen if it takes a while), then show it.
    private func openFromCloud(_ url: URL) {
        let tracker = CloudDownload { status in
            Task { @MainActor in download = status }
        }
        downloadTracker = tracker
        Task {
            do {
                let local = try await Task.detached(priority: .userInitiated) { () -> URL in
                    let scratch = try ExtractionStore.newPreviewFolder()
                    let target = scratch.appendingPathComponent(url.lastPathComponent)
                    try ExtractionStore.copyCoordinated(from: url, to: target, download: tracker)
                    return target
                }.value
                download = nil
                show(local)
            } catch {
                download = nil
                if !tracker.isCancelled {
                    errorMessage = String(localized: "Couldn't open “\(url.lastPathComponent)”: \(error.localizedDescription)")
                }
            }
            downloadTracker = nil
        }
    }

    private func reload() {
        let target = folder
        if isExternal {
            // Cloud folders can be slow to list; don't block the screen.
            Task {
                contents = await Task.detached(priority: .userInitiated) {
                    ExtractionStore.contents(of: target)
                }.value
            }
        } else {
            contents = ExtractionStore.contents(of: target)
        }
    }

    private func delete(at offsets: IndexSet) {
        let items = filtered
        deleteItems(offsets.map { items[$0] })
    }

    private func deleteItems(_ urls: [URL]) {
        do {
            try ExtractionStore.deleteOriginals(urls)
        } catch {
            errorMessage = String(localized: "Couldn't delete: \(error.localizedDescription)")
        }
        reload()
        router.refresh()
        if !isExternal { SpotlightIndexer.reindexAll() }
    }

    private func rename(_ url: URL, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != url.lastPathComponent else { return }
        do {
            _ = try ExtractionStore.rename(url, to: trimmed)
        } catch CocoaError.fileWriteFileExists {
            errorMessage = String(localized: "There's already an item named “\(trimmed)” here.")
        } catch {
            errorMessage = String(localized: "Couldn't rename: \(error.localizedDescription)")
        }
        reload()
        router.refresh()
        if !isExternal { SpotlightIndexer.reindexAll() }
    }

    private func makeFolder(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try ExtractionStore.makeFolder(in: folder, named: trimmed.isEmpty ? String(localized: "New Folder") : trimmed)
        } catch {
            errorMessage = String(localized: "Couldn't create the folder: \(error.localizedDescription)")
        }
        reload()
        router.refresh()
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

    private func askPassword(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        zipPassword = ""
        passwordTarget = urls
    }

    enum CompressFormat { case zip, sevenZip, tarGz }

    private func compress(_ urls: [URL], as format: CompressFormat = .zip) {
        let target: ZipCreator.Format
        switch format {
        case .zip: target = .zip
        case .sevenZip: target = .sevenZip
        case .tarGz: target = .tarGz
        }
        runCompression(urls, format: target, busy: String(localized: "Compressing…"))
    }

    private func compressWithPassword(_ urls: [URL], password: String) {
        guard !password.isEmpty else { return }
        runCompression(urls, format: .encryptedZip(password: password), busy: String(localized: "Encrypting…"))
    }

    private func runCompression(_ urls: [URL], format: ZipCreator.Format, busy: String) {
        guard let url = urls.first, compressJob == nil else { return }
        if isSelecting {
            isSelecting = false
            selection.removeAll()
        }

        let inBackground = AppSettings.compressInBackground
        let control = CompressionControl(pauseInBackground: !inBackground)
        let name = urls.count == 1 ? url.lastPathComponent : String(localized: "\(urls.count) items")
        compressJob = CompressJob(title: busy, inBackground: inBackground, control: control)
        if inBackground {
            BackgroundActivity.shared.begin(title: String(localized: "Compressing \(name)")) {
                control.cancel()
            }
        }

        let throttle = ProgressThrottle()
        let report: @Sendable (Double, String) -> Void = { value, file in
            guard throttle.shouldSend(value) else { return }
            Task { @MainActor in
                guard compressJob?.control === control else { return }
                compressJob?.progress = value
                if !file.isEmpty { compressJob?.file = file }
                if inBackground { BackgroundActivity.shared.update(progress: value, file: file) }
            }
        }

        Task {
            var succeeded = false
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try ZipCreator.compress(urls, as: format, control: control, progress: report)
                }.value
                succeeded = true
                if result.movedElsewhere {
                    let parent = result.archive.deletingLastPathComponent().standardizedFileURL
                    let place: String
                    if parent == folder.standardizedFileURL {
                        place = String(localized: "this folder")
                    } else if parent == ExtractionStore.documents.standardizedFileURL {
                        place = String(localized: "Extracted Files")
                    } else {
                        place = parent.lastPathComponent
                    }
                    infoMessage = String(localized: "Saved “\(result.archive.lastPathComponent)” in \(place), because iOS doesn't let the app save next to “\(url.lastPathComponent)”.")
                }
            } catch {
                if !control.isCancelled {
                    errorMessage = String(localized: "Couldn't create the archive: \(error.localizedDescription)")
                }
            }
            control.finish()
            if inBackground { BackgroundActivity.shared.end(success: succeeded) }
            compressJob = nil
            reload()
            router.refresh()
        }
    }

    private func compressCard(_ job: CompressJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: job.progress) {
                HStack {
                    Text(job.title)
                    Spacer()
                    Text(job.progress, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                .font(.subheadline.weight(.semibold))
            } currentValueLabel: {
                Text(job.file)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Text(job.inBackground
                 ? "You can switch apps. Compressing keeps going."
                 : "Compressing pauses if you switch apps. Change this in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Cancel", role: .destructive) { job.control.cancel() }
                .frame(maxWidth: .infinity)
        }
        .padding(20)
        .frame(maxWidth: 360)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding()
    }

    /// Jumps to this folder in Apple's Files app (uses the shareddocuments:// scheme).
    private func openInFilesApp() {
        if let url = ExtractionStore.filesAppLink(for: folder) {
            openURL(url)
        }
    }
}

/// Quick Look over the whole folder (swipe between files) for local folders;
/// a single file for cloud folders, where we preview a downloaded copy.
private struct FolderQuickLook: ViewModifier {
    @Binding var previewURL: URL?
    let files: [URL]
    let useList: Bool

    func body(content: Content) -> some View {
        if useList {
            content.quickLookPreview($previewURL, in: files)
        } else {
            content.quickLookPreview($previewURL)
        }
    }
}

/// A folder from the sidebar's Folders section (Google Drive, OneDrive…).
struct ConnectedFolderView: View {
    let id: UUID
    @State private var folders = ConnectedFolders.shared
    @State private var url: URL?
    @State private var checked = false

    var body: some View {
        Group {
            if let url, let folder = folders.folder(id) {
                FolderBrowserView(folder: url, title: folder.name)
            } else if checked {
                ContentUnavailableView {
                    Label("Folder Not Available", systemImage: "questionmark.folder")
                } description: {
                    Text("It may have been deleted or moved, or you may be signed out of Google Drive or OneDrive. Open their app to check, or remove this folder and add it again.")
                } actions: {
                    Button("Try Again") { resolve() }
                        .buttonStyle(.borderedProminent)
                    Button("Remove from Sidebar", role: .destructive) { folders.remove(id) }
                }
            } else {
                ProgressView()
            }
        }
        .task { resolve() }
    }

    private func resolve() {
        if let resolved = folders.resolve(id), FileManager.default.fileExists(atPath: resolved.path) {
            url = resolved
        } else {
            url = nil
        }
        checked = true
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
