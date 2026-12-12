import SwiftUI

struct HomeView: View {
    @Environment(AppRouter.self) private var router
    @State private var showImporter = false
    @State private var folders: [URL] = []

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
                                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Open RAR File")
                                    .font(.headline)
                                Text("From Files, iCloud Drive or Downloads")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .tint(.primary)
                } footer: {
                    Text("Tip: in the Files app, tap a .rar file, then Share › RAR Extractor.")
                }

                Section("Extracted") {
                    if folders.isEmpty {
                        Text("Nothing extracted yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(folders, id: \.self) { folder in
                            NavigationLink {
                                FolderBrowserView(folder: folder)
                            } label: {
                                FileRow(url: folder)
                            }
                        }
                        .onDelete(perform: deleteFolders)
                    }
                }
            }
            .navigationTitle("RAR Extractor")
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.rarArchive],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    router.open(url)
                }
            }
            .sheet(item: $router.openedArchive, onDismiss: refresh) { opened in
                ArchiveView(url: opened.url)
            }
            .onAppear(perform: refresh)
            .refreshable { refresh() }
        }
    }

    private func refresh() {
        folders = ExtractionStore.contents(of: ExtractionStore.documents)
    }

    private func deleteFolders(at offsets: IndexSet) {
        for index in offsets {
            try? FileManager.default.removeItem(at: folders[index])
        }
        refresh()
    }
}
