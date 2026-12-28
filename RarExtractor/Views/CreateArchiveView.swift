import SwiftUI
import UniformTypeIdentifiers

/// Home screen › Create Archive: pick files and folders from anywhere, choose a format,
/// and the archive is built in the background (progress shows in the bar at the bottom).
/// It's saved in Extracted Files. Long-press › Compress in a folder still works too.
struct CreateArchiveView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = Store.shared
    @State private var items: [URL] = []
    @State private var name = ""
    /// The name UnboxR suggested last; replaced as items change, unless the user typed their own.
    @State private var suggestedName = ""
    @State private var format: Choice = .zip
    @State private var password = ""
    @State private var confirm = ""
    @State private var picker: PickerMode?
    @State private var pickerMode: PickerMode?
    @State private var size: CompressionEstimate.Size?
    @State private var showPro = false

    enum PickerMode { case files, folder }

    enum Choice: String, CaseIterable, Identifiable {
        case zip, passwordZip, sevenZip, tarGz
        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .zip: return "ZIP"
            case .passwordZip: return "ZIP with Password"
            case .sevenZip: return "7z (smaller)"
            case .tarGz: return "TAR.GZ"
            }
        }

        var note: LocalizedStringKey {
            switch self {
            case .zip: return "Opens on any phone or computer."
            case .passwordZip: return "AES-256 encrypted. Anyone opening it needs the password. Pro."
            case .sevenZip: return "Smaller files, but slower to make. Needs an app like 7-Zip or UnboxR to open."
            case .tarGz: return "Common on Mac and Linux."
            }
        }
    }

    private var choices: [Choice] {
        ZipCreator.canCreate7zAndTar ? Choice.allCases : [.zip, .passwordZip]
    }

    private var passwordProblem: LocalizedStringKey? {
        guard format == .passwordZip else { return nil }
        if password.isEmpty { return "Enter a password." }
        if password != confirm { return "The passwords don't match." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(items, id: \.self) { url in
                        Label(url.lastPathComponent, systemImage: url.hasDirectoryPath ? "folder.fill" : FileIcon.symbol(for: url.lastPathComponent))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .onDelete { offsets in
                        items.remove(atOffsets: offsets)
                        itemsChanged()
                    }
                    Button("Add Files…", systemImage: "doc.badge.plus") { open(.files) }
                    Button("Add a Folder…", systemImage: "folder.badge.plus") { open(.folder) }
                } header: {
                    Text("What to put in it")
                } footer: {
                    if items.isEmpty {
                        Text("Pick files from iCloud Drive, On My iPhone or any app that shows in Files. Add as many as you like.")
                    } else if let size {
                        Text("\(items.count) items · \(StorageCheck.format(size.bytes))")
                    }
                }

                Section("Name") {
                    TextField("Archive name", text: $name)
                        .autocorrectionDisabled()
                }

                Section {
                    Picker("Format", selection: $format) {
                        ForEach(choices) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .onChange(of: format) { _, newValue in
                        if newValue == .passwordZip && !store.isPro {
                            showPro = true
                            format = .zip
                        }
                    }
                } header: {
                    Text("Format")
                } footer: {
                    Text(format.note)
                }

                if format == .passwordZip {
                    Section {
                        SecureField("Password", text: $password)
                        SecureField("Type it again", text: $confirm)
                    } footer: {
                        if let passwordProblem, !confirm.isEmpty {
                            Text(passwordProblem).foregroundStyle(.red)
                        } else {
                            Text("There's no way to open the ZIP without this password, so keep it somewhere safe.")
                        }
                    }
                }

                Section {
                    Button {
                        create()
                    } label: {
                        Text("Create Archive")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(items.isEmpty || passwordProblem != nil)
                    .listRowBackground(Color.clear)
                } footer: {
                    Text(estimateText)
                }
            }
            .navigationTitle("Create Archive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: Binding(get: { picker != nil }, set: { if !$0 { picker = nil } }),
                allowedContentTypes: pickerMode == .folder ? [.folder] : [.item],
                allowsMultipleSelection: true
            ) { result in
                picker = nil
                guard case .success(let picked) = result else { return }
                for url in picked where !items.contains(url) { items.append(url) }
                itemsChanged()
            }
            .proSheet(isPresented: $showPro)
            .onAppear {
                #if DEBUG
                // Automated simulator screenshots: show some files instead of the file picker.
                if UserDefaults.standard.string(forKey: "screenshotScreen") == "create", items.isEmpty {
                    items = ["Holiday Photos", "Project Files.zip"].map { ExtractionStore.documents.appendingPathComponent($0) }
                    itemsChanged()
                    name = "For Grandma"
                }
                #endif
                if items.isEmpty { open(.files) }
            }
        }
    }

    private var estimateText: String {
        guard let size, !items.isEmpty else {
            return String(localized: "Saved in Extracted Files. You can keep using the app while it's made.")
        }
        let seconds = CompressionEstimate.seconds(for: size, format: zipFormat)
        return String(localized: "Saved in Extracted Files. It should take \(CompressionEstimate.describe(seconds)), and you can keep using the app meanwhile.")
    }

    private var zipFormat: ZipCreator.Format {
        switch format {
        case .zip: return .zip
        case .passwordZip: return .encryptedZip(password: password)
        case .sevenZip: return .sevenZip
        case .tarGz: return .tarGz
        }
    }

    private func open(_ mode: PickerMode) {
        pickerMode = mode
        picker = mode
    }

    private func itemsChanged() {
        if name.isEmpty || name == suggestedName {
            if items.count == 1, let first = items.first {
                suggestedName = first.hasDirectoryPath ? first.lastPathComponent : first.deletingPathExtension().lastPathComponent
            } else {
                suggestedName = String(localized: "Archive")
            }
            name = suggestedName
        }
        let current = items
        size = nil
        Task {
            let measured = await Task.detached(priority: .userInitiated) { () -> CompressionEstimate.Size in
                let scoped = current.map { $0.startAccessingSecurityScopedResource() }
                defer { for (url, ok) in zip(current, scoped) where ok { url.stopAccessingSecurityScopedResource() } }
                return CompressionEstimate.measure(current)
            }.value
            if current == items { size = measured }
        }
    }

    private func create() {
        guard !items.isEmpty, passwordProblem == nil else { return }
        if format == .passwordZip && !store.isPro { showPro = true; return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        CompressionManager.shared.enqueueCreate(items, as: zipFormat,
                                                named: trimmed.isEmpty ? String(localized: "Archive") : trimmed,
                                                in: ExtractionStore.documents, size: size)
        dismiss()
    }
}
