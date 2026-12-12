import SwiftUI

struct HomeView: View {
    @Environment(AppRouter.self) private var router
    @State private var showImporter = false
    @State private var showAbout = false
    @State private var folders: [URL] = []
    @State private var compressing = false
    @State private var errorMessage: String?

    var body: some View {
        @Bindable var router = router

        NavigationStack {
            List {
                Section {
                    Button {
                        showImporter = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "archivebox.fill")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .frame(width: 48, height: 48)
                                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Open Archive")
                                    .font(.headline)
                                Text("RAR, ZIP, 7z, TAR, GZ · CBR/CBZ comics")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .tint(.primary)
                } footer: {
                    Text("Multi-part RAR? Select all the parts (part1, part2…) together.\nTip: in the Files app, tap Share › Extract to unpack without opening this app.")
                }

                Section("Extracted") {
                    if folders.isEmpty {
                        Text("Nothing extracted yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(folders, id: \.self) { item in
                            row(for: item)
                        }
                        .onDelete(perform: deleteItems)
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
                isPresented: $showImporter,
                allowedContentTypes: [.data],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    router.open(urls)
                }
            }
            .sheet(item: $router.openedArchive, onDismiss: refresh) { opened in
                ArchiveView(urls: opened.urls)
                    .environment(router)
            }
            .sheet(isPresented: $showAbout) { AboutView() }
            .overlay {
                if compressing {
                    ProgressView("Compressing…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .alert("Something Went Wrong",
                   isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear(perform: refresh)
            .refreshable { refresh() }
        }
    }

    @ViewBuilder
    private func row(for item: URL) -> some View {
        if item.isDirectory {
            NavigationLink {
                FolderBrowserView(folder: item)
            } label: {
                FileRow(url: item)
            }
            .contextMenu { itemMenu(item) }
        } else {
            Button {
                if ArchiveExtensions.isArchive(item) { router.open([item]) }
            } label: {
                FileRow(url: item)
            }
            .tint(.primary)
            .contextMenu { itemMenu(item) }
        }
    }

    @ViewBuilder
    private func itemMenu(_ item: URL) -> some View {
        ShareLink(item: item)
        Button("Compress to ZIP", systemImage: "doc.zipper") { compress(item) }
        if let link = ExtractionStore.filesAppLink(for: item.isDirectory ? item : item.deletingLastPathComponent()) {
            Link(destination: link) { Label("Show in Files", systemImage: "folder") }
        }
    }

    private func refresh() {
        folders = ExtractionStore.contents(of: ExtractionStore.documents)
    }

    private func compress(_ item: URL) {
        compressing = true
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated) { try ZipCreator.zip(item) }.value
            } catch {
                errorMessage = "Couldn't create the ZIP: \(error.localizedDescription)"
            }
            compressing = false
            refresh()
        }
    }

    private func deleteItems(at offsets: IndexSet) {
        for index in offsets {
            try? FileManager.default.removeItem(at: folders[index])
        }
        refresh()
    }
}
