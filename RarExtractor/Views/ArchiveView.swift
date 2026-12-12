import SwiftUI
import UniformTypeIdentifiers

/// Shows what's inside an archive and lets the user extract all or some of it.
struct ArchiveView: View {
    let url: URL

    @State private var model = ArchiveViewModel()
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var showFolderPicker = false
    @State private var idsForFolderPicker: Set<String>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(model.archiveName)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                            .disabled(model.isExtracting)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        if case .ready = model.phase, model.summary != nil {
                            Button(editMode.isEditing ? "Done" : "Select") {
                                withAnimation {
                                    editMode = editMode.isEditing ? .inactive : .active
                                    if !editMode.isEditing { selection.removeAll() }
                                }
                            }
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) { bottomBar }
                .environment(\.editMode, $editMode)
                .alert("Password Required", isPresented: $model.showPasswordPrompt) {
                    SecureField("Password", text: $model.passwordInput)
                    Button("Cancel", role: .cancel) { model.cancelPasswordPrompt() }
                    Button("Unlock") { model.submitPassword() }
                } message: {
                    Text(model.passwordError ?? "Enter the password for “\(model.archiveName)”.")
                }
                // "Extract to…": pick any folder in the Files app (iCloud Drive, Downloads, On My iPhone…)
                .fileImporter(
                    isPresented: $showFolderPicker,
                    allowedContentTypes: [.folder],
                    allowsMultipleSelection: false
                ) { result in
                    if case .success(let urls) = result, let folder = urls.first {
                        model.extract(idsForFolderPicker, into: folder)
                    }
                    idsForFolderPicker = nil
                }
        }
        .interactiveDismissDisabled(model.isExtracting)
        .task { model.load(from: url) }
        .onDisappear { model.cleanUp() }
    }

    // MARK: - Main content

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .idle, .loading:
            ProgressView("Reading archive…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .locked:
            ContentUnavailableView {
                Label("Locked Archive", systemImage: "lock.fill")
            } description: {
                Text("Even the file list is encrypted. Enter the password to see what's inside.")
            } actions: {
                Button("Enter Password") { model.unlockTapped() }
                    .buttonStyle(.borderedProminent)
            }

        case .failed(let message):
            ContentUnavailableView(
                "Couldn't Open Archive",
                systemImage: "exclamationmark.triangle",
                description: Text(message)
            )

        case .ready, .extracting, .done:
            if let summary = model.summary {
                entryList(summary)
            }
        }
    }

    private func entryList(_ summary: ArchiveSummary) -> some View {
        List(selection: $selection) {
            Section {
                LabeledContent("Files", value: "\(summary.fileCount)")
                LabeledContent("Total size", value: summary.formattedTotalSize)
                if summary.needsPassword {
                    Label("Files are password protected", systemImage: "lock.fill")
                        .foregroundStyle(.orange)
                }
                if summary.isMultiVolume {
                    Label("This is one part of a multi-part archive. Files split across parts can't be extracted.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if let comment = summary.comment, !comment.isEmpty {
                    Text(comment)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .selectionDisabled()

            Section("Contents") {
                ForEach(summary.items) { item in
                    ArchiveItemRow(item: item)
                        .swipeActions(edge: .trailing) {
                            if case .ready = model.phase {
                                Button("Extract") { model.extract([item.id]) }
                                    .tint(.accentColor)
                            }
                        }
                }
            }
        }
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        switch model.phase {
        case .ready where model.summary != nil:
            let picked = editMode.isEditing && !selection.isEmpty
            barContainer {
                VStack(spacing: 8) {
                    Button {
                        model.extract(picked ? selection : nil)
                        editMode = .inactive
                        selection.removeAll()
                    } label: {
                        Label(picked ? "Extract \(selection.count) Selected" : "Extract All",
                              systemImage: "arrow.down.doc.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        idsForFolderPicker = picked ? selection : nil
                        editMode = .inactive
                        selection.removeAll()
                        showFolderPicker = true
                    } label: {
                        Label("Extract to…", systemImage: "folder.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)
            }

        case .extracting:
            barContainer {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: model.progress) {
                        HStack {
                            Text("Extracting…")
                            Spacer()
                            Text(model.progress, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit()
                        }
                        .font(.subheadline.weight(.semibold))
                    } currentValueLabel: {
                        Text(model.currentFile)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Button("Cancel", role: .destructive) { model.cancelExtraction() }
                        .frame(maxWidth: .infinity)
                }
            }

        case .done(let folder, let external):
            barContainer {
                VStack(spacing: 10) {
                    Label(external
                          ? "Saved to “\(folder.lastPathComponent)” in the folder you picked"
                          : "Saved to Files › On My iPhone › RAR Extractor › \(folder.lastPathComponent)",
                          systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .multilineTextAlignment(.center)
                    HStack {
                        if external {
                            // We only had access to that folder while extracting,
                            // so hand off to Apple's Files app to browse it.
                            Button {
                                if let link = ExtractionStore.filesAppLink(for: folder) { openURL(link) }
                            } label: {
                                Text("Open in Files").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            NavigationLink {
                                FolderBrowserView(folder: folder)
                            } label: {
                                Text("Show Files").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        Button {
                            dismiss()
                        } label: {
                            Text("Done").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                }
            }

        default:
            EmptyView()
        }
    }

    private func barContainer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding()
            .frame(maxWidth: .infinity)
            .background(.bar)
    }
}

// MARK: - Row

struct ArchiveItemRow: View {
    let item: ArchiveItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.isDirectory ? "folder.fill" : FileIcon.symbol(for: item.name))
                .foregroundStyle(item.isDirectory ? Color.accentColor : Color.secondary)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !item.parentPath.isEmpty {
                    Text(item.parentPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 8)

            if item.isEncrypted {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if !item.isDirectory {
                Text(item.formattedSize)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}
