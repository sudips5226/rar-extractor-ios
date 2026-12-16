import SwiftUI
import UniformTypeIdentifiers

/// Home › Join Split Files. Works only in folders UnboxR can already see (Extracted Files and
/// folders added to the sidebar): the Files picker hands over just the files you tap, so picking
/// one part of 36 could never find the rest. Here, any set in the folder is found by itself.
struct JoinPartsView: View {
    /// Opens these files as one archive (the sheet closes first).
    let onOpen: ([URL]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var folders = ConnectedFolders.shared
    @State private var addingFolder = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Works with parts in Extracted Files or in a folder you've added to UnboxR. Parts somewhere else? Add their folder first.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Section("Where are the parts?") {
                    NavigationLink {
                        PartSetsFolderView(folder: ExtractionStore.documents, title: String(localized: "Extracted Files"), onOpen: open)
                    } label: {
                        Label("Extracted Files", systemImage: "folder")
                    }
                    ForEach(folders.folders) { folder in
                        if let url = folders.resolve(folder.id) {
                            NavigationLink {
                                PartSetsFolderView(folder: url, title: folder.name, onOpen: open)
                            } label: {
                                Label(folder.name, systemImage: folder.symbol)
                            }
                        }
                    }
                    Button("Add Folder…", systemImage: "plus.circle") { addingFolder = true }
                }
            }
            .navigationTitle("Join Split Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .fileImporter(isPresented: $addingFolder, allowedContentTypes: [.folder]) { result in
                guard case .success(let url) = result else { return }
                if !folders.add(url) {
                    message = String(localized: "iOS didn't allow access to “\(url.lastPathComponent)”. Try a different folder.")
                }
            }
            .alert("UnboxR", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
    }

    private func open(_ urls: [URL]) {
        dismiss()
        // Let this sheet finish closing before the archive screen appears.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { onOpen(urls) }
    }
}

/// One folder: the sets in it (Open / Join), plus its subfolders.
private struct PartSetsFolderView: View {
    let folder: URL
    let title: String
    let onOpen: ([URL]) -> Void

    @State private var sets: [PartSet] = []
    @State private var subfolders: [URL] = []
    @State private var loaded = false
    @State private var busy = false
    @State private var message: String?
    @State private var joined: URL?

    var body: some View {
        List {
            if !sets.isEmpty {
                Section("Split and multi-part files") {
                    ForEach(sets) { set in row(set) }
                }
            }
            if !subfolders.isEmpty {
                Section("Folders") {
                    ForEach(subfolders, id: \.self) { sub in
                        NavigationLink {
                            PartSetsFolderView(folder: sub, title: sub.lastPathComponent, onOpen: onOpen)
                        } label: {
                            Label(sub.lastPathComponent, systemImage: "folder")
                        }
                    }
                }
            }
        }
        .overlay {
            if !loaded {
                ProgressView()
            } else if sets.isEmpty && subfolders.isEmpty {
                ContentUnavailableView("No Split Files Here", systemImage: "rectangle.stack",
                                       description: Text("Parts look like movie.mp4.001, movie.mp4.002… or archive.part1.rar, archive.part2.rar…"))
            }
            if busy {
                ProgressView("Joining parts…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .alert("UnboxR", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
        .alert("Parts Joined", isPresented: Binding(get: { joined != nil }, set: { if !$0 { joined = nil } })) {
            if let joined, ArchiveExtensions.isArchive(joined) {
                Button("Open") { onOpen([joined]) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Saved “\(joined?.lastPathComponent ?? "")” in this folder.")
        }
    }

    @ViewBuilder
    private func row(_ set: PartSet) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(set.name, systemImage: set.kind == .rar ? "archivebox" : "rectangle.stack")
                .lineLimit(1)
                .truncationMode(.middle)
            if set.isComplete {
                Group {
                    if set.kind == .rar {
                        Text("\(set.urls.count) parts · open them together")
                    } else {
                        Text("\(set.urls.count) parts")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text("Missing: \(set.missing.prefix(3).joined(separator: ", "))\(set.missing.count > 3 ? "…" : "")")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                if set.isArchive {
                    Button("Open") { onOpen(set.urls) }
                        .buttonStyle(.borderedProminent)
                }
                if set.kind == .numbered {
                    Button("Join into One File") { join(set) }
                        .buttonStyle(.bordered)
                }
            }
            .disabled(!set.isComplete || busy)
            .controlSize(.small)
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        let target = folder
        let result = await Task.detached(priority: .userInitiated) { () -> ([PartSet], [URL]) in
            let sets = PartSet.scan(target)
            let subs = ((try? FileManager.default.contentsOfDirectory(at: target, includingPropertiesForKeys: [.isDirectoryKey],
                                                                       options: [.skipsHiddenFiles])) ?? [])
                .filter { $0.hasDirectoryPath || $0.isDirectory }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            return (sets, subs)
        }.value
        sets = result.0
        subfolders = result.1
        loaded = true
    }

    /// Joins into this folder. Written to temporary storage first, so iCloud only sees the finished file.
    private func join(_ set: PartSet) {
        busy = true
        let destination = folder
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                Result {
                    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("join-\(UUID().uuidString)")
                    try SplitJoiner.join(set.urls, into: temp)
                    let target = ExtractionStore.uniqueURL(for: set.name, in: destination)
                    do { return try CoordinatedFiles.move(temp, to: target) } catch {
                        try? FileManager.default.removeItem(at: temp)
                        throw error
                    }
                }
            }.value
            busy = false
            switch outcome {
            case .success(let url): joined = url
            case .failure(let error): message = String(localized: "Couldn't join the files: \(error.localizedDescription)")
            }
            await load()
        }
    }
}
