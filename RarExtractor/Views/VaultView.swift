import SwiftUI

/// The Vault: a private folder that isn't visible in the Files app and needs
/// Face ID / Touch ID / passcode to open.
struct VaultView: View {
    @Environment(VaultLock.self) private var lock

    var body: some View {
        Group {
            if lock.isUnlocked {
                FolderBrowserView(folder: VaultStore.folder, title: "Vault")
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Lock", systemImage: "lock.fill") { lock.lock() }
                        }
                    }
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
    }
}
