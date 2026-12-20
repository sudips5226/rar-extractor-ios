import SwiftUI

/// A shelf of comics (CBR / CBZ / CB7) with covers and reading progress.
struct ComicLibraryView: View {
    @Environment(AppRouter.self) private var router
    @State private var comics: [URL] = []
    @State private var opening: URL?
    @State private var reader: ReaderSession?
    @State private var errorMessage: String?
    @State private var showImporter = false
    @State private var store = Store.shared
    @State private var showPro = false

    struct ReaderSession: Identifiable {
        let id = UUID()
        let source: ArchiveSource
        let title: String
        let pages: [ArchiveItem]
        let progressKey: String
    }

    private let columns = [GridItem(.adaptive(minimum: 120, maximum: 180), spacing: 16)]

    var body: some View {
        ScrollView {
            if comics.isEmpty {
                ContentUnavailableView {
                    Label("No Comics Yet", systemImage: "books.vertical")
                } description: {
                    Text("Open a CBR or CBZ comic and tap Add to Comics Library, or import some here. Adding comics is part of UnboxR Pro; reading them is free.")
                } actions: {
                    Button("Import Comics…") { importTapped() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.top, 60)
            } else {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(comics, id: \.self) { comic in
                        Button {
                            read(comic)
                        } label: {
                            ComicCover(url: comic, isOpening: opening == comic)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            ShareLink(item: comic)
                            Button("Open as Archive", systemImage: "archivebox") { router.open([comic]) }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                try? FileManager.default.removeItem(at: comic)
                                reload()
                            }
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Comics")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Import", systemImage: "plus") { importTapped() }
            }
        }
        .proSheet(isPresented: $showPro)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls {
                let target = ExtractionStore.uniqueURL(for: url.lastPathComponent, in: ComicLibrary.folder)
                try? ExtractionStore.copyCoordinated(from: url, to: target)
            }
            reload()
        }
        .fullScreenCover(item: $reader, onDismiss: { reload() }) { session in
            ComicReaderView(source: session.source, password: nil, title: session.title,
                            pages: session.pages, progressKey: session.progressKey)
                .onDisappear { session.source.discard() }
        }
        .alert("Couldn't Open Comic",
               isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? String(localized: ""))
        }
        .onAppear(perform: reload)
        .onChange(of: router.refreshToken) { _, _ in reload() }
    }

    /// Adding comics to the library is Pro (reading them never is).
    private func importTapped() {
        guard store.isPro else { showPro = true; return }
        showImporter = true
    }

    private func reload() {
        comics = ComicLibrary.comics()
    }

    private func read(_ comic: URL) {
        guard opening == nil else { return }
        opening = comic
        Task {
            defer { opening = nil }
            do {
                let (source, summary) = try await Task.detached(priority: .userInitiated) { () -> (ArchiveSource, ArchiveSummary) in
                    let source = try ArchiveImporter.makeSource(from: [comic])
                    return (source, try ArchiveEngine.open(source, password: nil))
                }.value
                guard !summary.imagePages.isEmpty else {
                    source.discard()
                    errorMessage = String(localized: "There are no pictures in this file.")
                    return
                }
                reader = ReaderSession(
                    source: source,
                    title: comic.deletingPathExtension().lastPathComponent,
                    pages: summary.imagePages,
                    progressKey: ComicLibrary.progressKey(name: comic.lastPathComponent, size: comic.fileSize)
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct ComicCover: View {
    let url: URL
    let isOpening: Bool
    @State private var image: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.secondary.opacity(0.15))
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "book.closed")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
                if isOpening {
                    Color.black.opacity(0.35)
                    ProgressView().tint(.white)
                }
            }
            .aspectRatio(2 / 3, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)

            Text(url.deletingPathExtension().lastPathComponent)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            let page = ComicLibrary.savedPage(for: ComicLibrary.progressKey(name: url.lastPathComponent, size: url.fileSize))
            if page > 0 {
                Text("Page \(page + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: url) {
            let comic = url
            image = await Task.detached(priority: .utility) { ComicLibrary.cover(for: comic) }.value
        }
    }
}
