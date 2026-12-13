import SwiftUI

/// The one-time "Pro" unlock. Only reachable when `Store.paywallEnabled` is on.
struct ProView: View {
    @State private var store = Store.shared

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "star.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.yellow, Color.accentColor)
                    Text("RAR Extractor Pro").font(.title2.bold())
                    Text("Pay once, yours forever. No subscription.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical)
            }

            Section("Pro features") {
                Label("Password-protected ZIPs (create & open)", systemImage: "lock.doc")
                Label("Face ID Vault", systemImage: "lock.shield")
                Label("Batch extract", systemImage: "square.stack.3d.down.right")
                Label("Browse archives in the Files app", systemImage: "externaldrive.connected.to.line.below")
                Label("Comic library, spreads & manga mode", systemImage: "books.vertical")
            }

            Section {
                if store.ownsPro {
                    Label("Pro is unlocked. Thank you!", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                } else if let pro = store.pro {
                    Button {
                        Task { await store.buy(pro) }
                    } label: {
                        Text("Unlock Pro for \(pro.displayPrice)")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("Pro will be available once the app is on the App Store.")
                        .foregroundStyle(.secondary)
                }
                Button("Restore Purchase") { Task { await store.restore() } }
            }
        }
        .navigationTitle("Pro")
        .task { await store.load() }
    }
}
