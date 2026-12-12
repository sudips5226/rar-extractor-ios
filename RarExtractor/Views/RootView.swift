import SwiftUI
import UniformTypeIdentifiers

/// Sidebar destinations. On iPad they appear side by side with their content;
/// on iPhone the sidebar is the home screen and each item pushes its screen.
enum SidebarItem: Hashable {
    case extracted
    case comics
    case vault
    case browsable
    case folder(URL)
}

/// The app's root: sidebar + detail. One per window (iPad supports several windows).
struct RootView: View {
    @State private var router = AppRouter()
    @State private var vault = VaultLock()
    @State private var selection: SidebarItem?
    @State private var columns: NavigationSplitViewVisibility = .all
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase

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
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { vault.lock() }
        }
        .onAppear {
            if sizeClass == .regular && selection == nil { selection = .extracted }
        }
        .task {
            FileProviderBridge.registerDomain()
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
        case .comics:
            ComicLibraryView()
        case .vault:
            VaultView()
        case .browsable:
            BrowsableArchivesView()
        case .folder(let url):
            FolderBrowserView(folder: url)
        case nil:
            ContentUnavailableView {
                Label("Open an Archive", systemImage: "archivebox")
            } description: {
                Text("Choose Open Archive, or drop a file on the sidebar.")
            }
        }
    }

    /// Files from the Share sheet / Files app, or rarextractor://open?file=Name.zip
    private func handle(_ url: URL) {
        if url.scheme == "rarextractor" {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let file = items.first(where: { $0.name == "file" })?.value {
                router.open([ExtractionStore.documents.appendingPathComponent(file)])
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
    @State private var showAbout = false
    @State private var recent: [URL] = []

    enum Importer { case open, batch }

    var body: some View {
        List(selection: $selection) {
            Section {
                Button {
                    importer = .open
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "archivebox.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Open Archive").font(.headline)
                            Text("RAR, ZIP, 7z, TAR, GZ · comics")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .tint(.primary)
                .keyboardShortcut("o", modifiers: .command)

                Button {
                    importer = .batch
                } label: {
                    Label("Batch Extract…", systemImage: "square.stack.3d.down.right")
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
            } footer: {
                Text("Multi-part RAR? Select all the parts together.")
            }

            Section("Library") {
                NavigationLink(value: SidebarItem.extracted) {
                    Label("Extracted Files", systemImage: "folder")
                }
                NavigationLink(value: SidebarItem.comics) {
                    Label("Comics", systemImage: "books.vertical")
                }
                NavigationLink(value: SidebarItem.vault) {
                    Label("Vault", systemImage: "lock.shield")
                }
                NavigationLink(value: SidebarItem.browsable) {
                    Label("In the Files App", systemImage: "externaldrive.connected.to.line.below")
                }
            }

            if !recent.isEmpty {
                Section("Recent") {
                    ForEach(recent, id: \.self) { url in
                        NavigationLink(value: SidebarItem.folder(url)) {
                            Label(url.lastPathComponent, systemImage: "folder.fill")
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .navigationTitle("RAR Extractor")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("About", systemImage: "info.circle") { showAbout = true }
            }
        }
        .fileImporter(
            isPresented: Binding(get: { importer != nil }, set: { if !$0 { importer = nil } }),
            allowedContentTypes: [.data],
            allowsMultipleSelection: true
        ) { result in
            let mode = importer
            importer = nil
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            if mode == .batch {
                router.startBatch(urls)
            } else {
                router.open(urls)
            }
        }
        .sheet(isPresented: $showAbout) { AboutView() }
        .onAppear(perform: loadRecent)
        .onChange(of: router.refreshToken) { _, _ in loadRecent() }
        .onDrop(of: [.item], isTargeted: nil) { providers in
            DropHelper.loadFiles(from: providers, into: ExtractionStore.incoming) { urls in
                let archives = urls.filter { ArchiveExtensions.isArchive($0) }
                if !archives.isEmpty { router.open(archives) }
            }
            return true
        }
    }

    private func loadRecent() {
        let items = ExtractionStore.contents(of: ExtractionStore.documents)
            .filter { $0.isDirectory && $0.lastPathComponent != "Comics" }
            .sorted { ($0.modificationDate ?? .distantPast) > ($1.modificationDate ?? .distantPast) }
        recent = Array(items.prefix(6))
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
