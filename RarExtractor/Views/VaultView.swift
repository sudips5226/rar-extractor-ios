import SwiftUI
import UniformTypeIdentifiers

/// The Vault: a private folder that isn't visible in the Files app and needs
/// Face ID / Touch ID / passcode to open.
struct VaultView: View {
    @Environment(VaultLock.self) private var lock
    @State private var store = Store.shared
    @State private var showPro = false
    @State private var picking = false
    @State private var busy = false
    @State private var message: String?
    /// Changing this makes the folder list reload after files are added.
    @State private var refreshID = UUID()

    var body: some View {
        Group {
            if lock.isUnlocked {
                FolderBrowserView(folder: VaultStore.folder, title: "Vault")
                    .id(refreshID)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Lock", systemImage: "lock.fill") { lock.lock() }
                        }
                        ToolbarItem(placement: .primaryAction) {
                            Button("Add Files", systemImage: "plus") {
                                // Adding to the Vault is Pro.
                                guard store.isPro else { showPro = true; return }
                                picking = true
                            }
                            .disabled(busy)
                        }
                    }
                    .overlay {
                        if busy {
                            ProgressView("Adding to Vault…")
                                .padding()
                                .background(.regularMaterial, in: .rect(cornerRadius: 12))
                        }
                    }
                    .fileImporter(isPresented: $picking, allowedContentTypes: [.item],
                                  allowsMultipleSelection: true) { result in
                        if case .success(let urls) = result, !urls.isEmpty { add(urls) }
                    }
                    .task { importFromShareSheet() }
            } else {
                ContentUnavailableView {
                    Label("Vault Locked", systemImage: "lock.shield.fill")
                } description: {
                    Text("Files in the Vault are hidden from the Files app and other apps.\nUnlock with \(lock.biometryName).")
                    if let error = lock.errorMessage {
                        Text(error).foregroundStyle(.red)
                    }
                } actions: {
                    Button("Unlock") { Task { await lock.unlock() } }
                        .buttonStyle(.borderedProminent)
                }
                .navigationTitle("Vault")
                .task { await lock.unlock() }
            }
        }
        .proSheet(isPresented: $showPro)
        .alert("Vault",
               isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    /// Moves files picked in the Files picker into the Vault.
    private func add(_ urls: [URL]) {
        busy = true
        // Remember where each file came from when UnboxR can get back there (its own folders,
        // sidebar folders), so Move Out of Vault can offer "Back to …".
        let origins = urls.map { VaultOrigins.origin(forParent: $0.deletingLastPathComponent()) }
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> (moved: Int, copied: Int, failed: [String]) in
                var moved = 0, copied = 0
                var failed: [String] = []
                for (url, origin) in zip(urls, origins) {
                    do {
                        let added = try VaultStore.add(from: url)
                        switch added.result {
                        case .moved:
                            moved += 1
                            VaultOrigins.record(added.item.lastPathComponent, origin)
                        case .copied: copied += 1
                        }
                    } catch {
                        failed.append(url.lastPathComponent)
                    }
                }
                return (moved, copied, failed)
            }.value
            busy = false
            refreshID = UUID()
            if !outcome.failed.isEmpty {
                message = String(localized: "Couldn't add: \(outcome.failed.joined(separator: ", "))")
            } else if outcome.copied > 0 {
                message = String(localized: "Added to the Vault. That location doesn't allow removing files, so the originals are still there too.")
            }
        }
    }

    /// Brings in anything sent with Share › Add to UnboxR Vault.
    private func importFromShareSheet() {
        let count = VaultStore.importInbox()
        if count > 0 {
            refreshID = UUID()
            message = String(localized: "Added \(count) items from the Share sheet.")
        }
    }
}
