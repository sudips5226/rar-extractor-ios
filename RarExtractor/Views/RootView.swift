import SwiftUI
import UniformTypeIdentifiers
import CoreSpotlight
import QuickLook

/// Sidebar destinations. On iPad they appear side by side with their content;
/// on iPhone the sidebar is the home screen and each item pushes its screen.
enum SidebarItem: Hashable {
    case extracted
    case comics
    case vault
    case browsable
    case folder(URL)
    /// A Google Drive / OneDrive / iCloud folder the user added.
    case connected(UUID)
}

/// The app's root: sidebar + detail. One per window (iPad supports several windows).
struct RootView: View {
    @State private var router = AppRouter()
    @State private var vault = VaultLock()
    @State private var selection: SidebarItem?
    @State private var columns: NavigationSplitViewVisibility = .all
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var compression = CompressionManager.shared

    var body: some View {
        @Bindable var router = router

        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(selection: $selection)
        } detail: {
            NavigationStack {
                detail
            }
            .id(selection)
        }
        .navigationSplitViewStyle(.balanced)
        // Compressing runs app-wide; its progress sits at the bottom of every screen.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CompressionBar()
        }
        .animation(.default, value: compression.current?.id)
        .onChange(of: compression.finishedCount) { _, _ in router.refresh() }
        .alert(compression.message?.isError == true ? LocalizedStringKey("Couldn't Compress") : LocalizedStringKey("Archive Saved"),
               isPresented: Binding(get: { compression.message != nil }, set: { if !$0 { compression.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(compression.message?.text ?? "")
        }
        .environment(router)
        .environment(vault)
        .sheet(item: $router.openedArchive, onDismiss: { router.refresh() }) { opened in
            ArchiveView(urls: opened.urls)
                .environment(router)
                .environment(vault)
                .modifier(PageSizedSheet())
        }
        .sheet(isPresented: $router.showBatch, onDismiss: { router.refresh() }) {
            BatchView(initialURLs: router.batchURLs)
        }
        .onOpenURL { url in handle(url) }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
            let url = SpotlightIndexer.url(for: id)
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            if url.isDirectory {
                selection = .folder(url)
            } else if ArchiveExtensions.isArchive(url) {
                router.open([url])
            } else {
                selection = .folder(url.deletingLastPathComponent())
                router.previewFile = url
            }
        }
        .quickLookPreview($router.previewFile)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { vault.lock() }
        }
        .onAppear {
            if sizeClass == .regular && selection == nil { selection = .extracted }
        }
        .task {
            // Know whether Pro was bought or the trial is running before any Pro button is tapped.
            await Store.shared.load()
        }
        .task {
            FileProviderBridge.registerDomain()
            SpotlightIndexer.reindexAll()
            #if DEBUG
            // Used by the automated simulator screenshots (launch argument -screenshotOpen <file>).
            if let file = UserDefaults.standard.string(forKey: "screenshotOpen") {
                router.open([ExtractionStore.documents.appendingPathComponent(file)])
            }
            #endif
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .extracted:
            FolderBrowserView(folder: ExtractionStore.documents, title: "Extracted Files")
        // Always open, even without Pro: putting things in is the Pro part,
        // so files people already added stay reachable after the trial ends.
        case .comics:
            ComicLibraryView()
        case .vault:
            VaultView()
        case .browsable:
            BrowsableArchivesView()
        case .folder(let url):
            FolderBrowserView(folder: url)
        case .connected(let id):
            ConnectedFolderView(id: id)
        case nil:
            ContentUnavailableView {
                Label("Extract or Create an Archive", systemImage: "archivebox")
            } description: {
                Text("Choose Extract Archive or Create Archive, or drop a file on the sidebar.")
            }
        }
    }

    /// Files from the Share sheet / Files app, or rarextractor://open?file=Name.zip
    private func handle(_ url: URL) {
        if url.scheme == "rarextractor" {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            switch url.host {
            case "folder":
                // From the home-screen widget.
                if let name = items.first(where: { $0.name == "name" })?.value {
                    let folder = ExtractionStore.documents.appendingPathComponent(name)
                    selection = FileManager.default.fileExists(atPath: folder.path) ? .folder(folder) : .extracted
                }
            case "home":
                break
            default:
                if let file = items.first(where: { $0.name == "file" })?.value {
                    router.open([ExtractionStore.documents.appendingPathComponent(file)])
                }
            }
            return
        }
        router.open([url])
    }
}

struct SidebarView: View {
    @Binding var selection: SidebarItem?
    @Environment(AppRouter.self) private var router
    @State private var importer: Importer?
    /// Which picker is showing. Kept separately because SwiftUI can clear
    /// `importer` (on dismiss) before the picker hands back its result.
    @State private var importerMode: Importer?
    @State private var showSettings = false
    @State private var store = Store.shared
    @State private var showPro = false
    @State private var showCreate = false
    @State private var showJoin = false
    @State private var showDownloadsHint = false
    @AppStorage("hideDownloadsPrompt") private var hideDownloadsPrompt = false
    @State private var deleteRecentTarget: URL?
    @AppStorage(AppSettings.Key.hasSeenWelcome) private var hasSeenWelcome = false
    @State private var recent: [URL] = []

    enum Importer { case open, batch, join, addFolder }

    @State private var downloads = DownloadManager.shared
    @State private var commands = CommandCenter.shared
    @State private var showLinkPrompt = false
    @State private var linkText = ""
    @State private var message: String?
    @State private var folders = ConnectedFolders.shared
    @State private var renaming: ConnectedFolders.Folder?
    @State private var renameText = ""

    var body: some View {
        List(selection: $selection) {
            Section {
                Button {
                    importerMode = .open
                    importer = .open
                } label: {
                    HomeActionLabel(title: "Extract Archive",
                                    subtitle: "Open RAR, ZIP, 7z, TAR, GZ · comics",
                                    symbol: "archivebox.fill", tint: .accentColor)
                }
                .tint(.primary)
                .keyboardShortcut("o", modifiers: .command)

                Button {
                    showCreate = true
                } label: {
                    HomeActionLabel(title: "Create Archive",
                                    subtitle: "Pack files and folders into ZIP or 7z",
                                    symbol: "doc.zipper", tint: .orange)
                }
                .tint(.primary)
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button {
                    guard store.isPro else { showPro = true; return }
                    importerMode = .batch
                    importer = .batch
                } label: {
                    HStack {
                        Label("Batch Extract…", systemImage: "square.stack.3d.down.right")
                        Spacer()
                        if !store.isPro { ProTag() }
                    }
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])

                Button {
                    showLinkPrompt = true
                } label: {
                    Label("Download from Link…", systemImage: "link.badge.plus")
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button {
                    showJoin = true
                } label: {
                    Label("Join Split Files (.001, .002…)", systemImage: "rectangle.stack.badge.plus")
                }
            } footer: {
                Text("Multi-part RAR? Keep the parts in one folder and tap any one of them.")
            }

            Section("Library") {
                NavigationLink(value: SidebarItem.extracted) {
                    Label("Extracted Files", systemImage: "folder")
                }
                // These open for everyone (so what's already inside stays reachable);
                // adding to them is Pro, so free users see the tag before they tap.
                NavigationLink(value: SidebarItem.comics) {
                    ProLabel(title: "Comics", systemImage: "books.vertical")
                }
                NavigationLink(value: SidebarItem.vault) {
                    ProLabel(title: "Vault", systemImage: "lock.shield")
                }
                NavigationLink(value: SidebarItem.browsable) {
                    ProLabel(title: "In the Files App", systemImage: "externaldrive.connected.to.line.below")
                }
            }

            Section {
                ForEach(folders.folders) { folder in
                    NavigationLink(value: SidebarItem.connected(folder.id)) {
                        Label(folder.name, systemImage: folder.symbol)
                            .lineLimit(1)
                    }
                    .contextMenu {
                        Button("Rename…", systemImage: "pencil") {
                            renameText = folder.name
                            renaming = folder
                        }
                        Button("Remove from Sidebar", systemImage: "minus.circle", role: .destructive) {
                            removeFolder(folder.id)
                        }
                    }
                    .swipeActions {
                        Button("Remove", role: .destructive) { removeFolder(folder.id) }
                    }
                }
                .onMove { folders.move(from: $0, to: $1) }

                if !hasDownloadsFolder && !hideDownloadsPrompt {
                    Button {
                        showDownloadsHint = true
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Add Your Downloads Folder", systemImage: "arrow.down.circle")
                            Text("Safari saves files there, so new downloads show up here ready to open.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button("Hide") { hideDownloadsPrompt = true }
                    }
                }

                Button {
                    importerMode = .addFolder
                    importer = .addFolder
                } label: {
                    Label("Add Folder…", systemImage: "plus.circle")
                }
            } header: {
                Text("Folders")
            } footer: {
                if folders.folders.isEmpty {
                    Text("Add a folder from iCloud Drive, On My iPhone, a USB drive or a cloud app that allows it, to browse it here and extract into it in one tap. Google Drive doesn't let apps pick its folders: open Drive files with Extract Archive.")
                }
            }

            if !downloads.downloads.isEmpty {
                Section {
                    ForEach(downloads.downloads) { download in
                        DownloadRow(download: download)
                            .swipeActions {
                                Button("Remove", role: .destructive) { downloads.cancel(download.id) }
                            }
                    }
                } header: {
                    HStack {
                        Text("Downloads")
                        Spacer()
                        Button("Clear") { downloads.clearFinished() }
                            .font(.caption)
                    }
                }
            }

            if !recent.isEmpty {
                Section {
                    ForEach(recent, id: \.self) { url in
                        NavigationLink(value: SidebarItem.folder(url)) {
                            Label(url.lastPathComponent, systemImage: "folder.fill")
                                .lineLimit(1)
                        }
                        .swipeActions {
                            Button("Remove") { RecentFolders.hide([url]); loadRecent() }
                        }
                        .contextMenu {
                            Button("Remove from Recent", systemImage: "eye.slash") {
                                RecentFolders.hide([url])
                                loadRecent()
                            }
                            Button("Delete Folder…", systemImage: "trash", role: .destructive) {
                                deleteRecentTarget = url
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Recent")
                        Spacer()
                        Button("Clear") {
                            RecentFolders.hide(recent)
                            loadRecent()
                        }
                        .font(.caption)
                    }
                }
            }
        }
        .navigationTitle("UnboxR")
        .toolbar {
            // Pro sits just left of Settings, so it's always easy to find.
            ToolbarItem(placement: .topBarTrailing) {
                ProBadgeButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
        .fileImporter(
            isPresented: Binding(get: { importer != nil }, set: { if !$0 { importer = nil } }),
            allowedContentTypes: importerMode == .addFolder ? [.folder] : [.data],
            allowsMultipleSelection: importerMode != .addFolder
        ) { result in
            let mode = importerMode
            importer = nil
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            switch mode {
            case .batch: router.startBatch(urls)
            case .addFolder:
                for url in urls where !folders.add(url) {
                    message = String(localized: "iOS didn't allow access to “\(url.lastPathComponent)”. Try a different folder.")
                }
                if let added = folders.folders.last { selection = .connected(added.id) }
            default:
                // Never hand a folder to the archive screen.
                let files = urls.filter { !$0.hasDirectoryPath }
                if !files.isEmpty { router.open(files) }
            }
        }
        .alert("Rename Folder",
               isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                if let folder = renaming { folders.rename(folder.id, to: renameText) }
            }
        } message: {
            Text("Only changes the name in this app's sidebar.")
        }
        .alert("Download from Link", isPresented: $showLinkPrompt) {
            TextField("https://example.com/file.zip", text: $linkText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) { linkText = "" }
            Button("Download") {
                if !downloads.start(linkText) { message = "That doesn't look like a web link." }
                linkText = ""
            }
        } message: {
            Text("Paste a direct link to a file. It keeps downloading if you switch apps, and opens when it's done.")
        }
        .alert("UnboxR",
               isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? String(localized: ""))
        }
        .onChange(of: commands.pending, initial: true) { _, command in
            // Control Center › Open Archive
            if command == .openPicker {
                commands.pending = nil
                importerMode = .open
                importer = .open
            }
        }
        .onChange(of: downloads.readyToOpen) { _, url in
            if let url {
                downloads.readyToOpen = nil
                router.open([url])
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showCreate) { CreateArchiveView() }
        .sheet(isPresented: $showJoin) {
            JoinPartsView { urls in router.open(urls) }
        }
        .alert("Add Your Downloads Folder", isPresented: $showDownloadsHint) {
            Button("Choose Folder") {
                importerMode = .addFolder
                importer = .addFolder
            }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text("On the next screen, choose iCloud Drive › Downloads (or On My iPhone › Downloads, if that's where Safari saves your files), then tap Open. UnboxR keeps access, so new downloads appear here.")
        }
        .confirmationDialog("Delete “\(deleteRecentTarget?.lastPathComponent ?? "")”?",
                            isPresented: Binding(get: { deleteRecentTarget != nil }, set: { if !$0 { deleteRecentTarget = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Folder", role: .destructive) {
                if let url = deleteRecentTarget {
                    do { try ExtractionStore.deleteOriginals([url]) } catch { message = error.localizedDescription }
                    router.refresh()
                    loadRecent()
                }
                deleteRecentTarget = nil
            }
        } message: {
            Text("The folder and everything in it are deleted from Extracted Files. This can't be undone.")
        }
        .proSheet(isPresented: $showPro)
        .sheet(isPresented: Binding(get: { !hasSeenWelcome && !isScreenshotRun }, set: { if !$0 { hasSeenWelcome = true } })) {
            WelcomeView()
        }
        .onAppear(perform: appeared)
        .onChange(of: router.refreshToken) { _, _ in loadRecent() }
        .onDrop(of: [.item], isTargeted: nil) { providers in
            DropHelper.loadFiles(from: providers, into: ExtractionStore.incoming) { urls in
                let archives = urls.filter { ArchiveExtensions.isArchive($0) }
                if !archives.isEmpty { router.open(archives) }
            }
            return true
        }
    }

    private func appeared() {
        loadRecent()
        #if DEBUG
        // Automated simulator screenshots: -screenshotScreen create | pro
        switch UserDefaults.standard.string(forKey: "screenshotScreen") {
        case "create": showCreate = true
        case "pro": showPro = true
        default: break
        }
        #endif
    }

    private func removeFolder(_ id: UUID) {
        if selection == .connected(id) { selection = nil }
        folders.remove(id)
    }

    /// Automated screenshots skip the welcome tour.
    private var isScreenshotRun: Bool {
        UserDefaults.standard.string(forKey: "screenshotOpen") != nil || ProcessInfo.processInfo.environment["SIMULATOR_SHOTS"] != nil
    }

    /// A sidebar folder called Downloads (from iCloud Drive or On My iPhone).
    private var hasDownloadsFolder: Bool {
        folders.folders.contains { $0.name.localizedCaseInsensitiveContains("Download") }
    }

    private func loadRecent() {
        let items = ExtractionStore.contents(of: ExtractionStore.documents)
            .filter { $0.isDirectory && $0.lastPathComponent != "Comics" }
            .filter { !RecentFolders.isHidden($0) }
            .sorted { ($0.modificationDate ?? .distantPast) > ($1.modificationDate ?? .distantPast) }
        recent = Array(items.prefix(6))
    }
}

/// Recent on the home screen is just history: people can take folders off it
/// (they come back if the folder is used again) without deleting anything.
enum RecentFolders {
    private static let key = "recentHidden"

    private static var hidden: [String: Date] {
        get { (UserDefaults.standard.dictionary(forKey: key) as? [String: Date]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func hide(_ urls: [URL]) {
        var map = hidden
        for url in urls { map[url.lastPathComponent] = Date() }
        hidden = map
    }

    /// Hidden until the folder changes again.
    static func isHidden(_ url: URL) -> Bool {
        guard let when = hidden[url.lastPathComponent] else { return false }
        return (url.modificationDate ?? .distantPast) <= when
    }
}

/// A sidebar row for something that opens for everyone but needs Pro to add to.
private struct ProLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    @State private var store = Store.shared

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            if !store.isPro { ProTag() }
        }
    }
}

/// The two big buttons at the top of the home screen.
private struct HomeActionLabel: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// On iPad, show archives in a big page-sized sheet instead of a small centered one.
struct PageSizedSheet: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.presentationSizing(.page)
        } else {
            content
        }
    }
}

private struct DownloadRow: View {
    let download: DownloadManager.Download

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(download.name, systemImage: "arrow.down.circle")
                .lineLimit(1)
                .truncationMode(.middle)
            switch download.status {
            case .downloading(let value):
                ProgressView(value: value)
            case .done:
                Text("Downloaded to Extracted Files › Downloads").font(.caption).foregroundStyle(.secondary)
            case .failed(let message):
                Text(message).font(.caption).foregroundStyle(.red).lineLimit(2)
            }
        }
    }
}

/// Copies dropped files (from other apps or Files) into a folder.
enum DropHelper {
    static func loadFiles(from providers: [NSItemProvider], into folder: URL, completion: @escaping @MainActor ([URL]) -> Void) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let group = DispatchGroup()
        let collector = DropCollector()

        for provider in providers {
            let typeID = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .data) ?? false }
                ?? provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .folder) ?? false }
            guard let typeID else { continue }
            let suggested = provider.suggestedName
            group.enter()
            provider.loadFileRepresentation(forTypeIdentifier: typeID) { url, _ in
                defer { group.leave() }
                guard let url else { return }
                var name = url.lastPathComponent
                if let suggested {
                    name = (suggested as NSString).pathExtension.isEmpty && !url.pathExtension.isEmpty
                        ? suggested + "." + url.pathExtension : suggested
                }
                let target = ExtractionStore.uniqueURL(for: name, in: folder)
                if (try? FileManager.default.copyItem(at: url, to: target)) != nil {
                    collector.add(target)
                }
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { completion(collector.urls) }
        }
    }
}

private final class DropCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [URL] = []

    func add(_ url: URL) {
        lock.lock(); items.append(url); lock.unlock()
    }

    var urls: [URL] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
}
