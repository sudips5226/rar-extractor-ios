import SwiftUI

/// The one-time "Pro" unlock and the free 7-day trial.
///
/// App Store Review Guideline 3.1.1: before the trial starts, this screen states how long it lasts,
/// which features lock when it ends, and what Pro costs after that. Keep those three things visible.
struct ProView: View {
    @State private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    /// Shows a Close button (when presented as a sheet).
    var showsClose = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "star.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.yellow, Color.accentColor)
                    Text("UnboxR Pro").font(.title2.bold())
                    Text("Pay once, yours forever. No subscription, no ads.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical)
            }

            Section {
                Label("Face ID Vault for private files", systemImage: "lock.shield")
                Label("Batch extract many archives at once", systemImage: "square.stack.3d.down.right")
                Label("Browse archives in the Files app", systemImage: "externaldrive.connected.to.line.below")
                Label("Create password-protected ZIPs", systemImage: "lock.doc")
                Label("Comics library, two-page spreads & manga mode", systemImage: "books.vertical")
                Label("Split big files into parts", systemImage: "square.split.2x1")
            } header: {
                Text("Pro features")
            } footer: {
                Text("Opening and extracting archives, including password-protected RAR and ZIP files, is always free. Anything you put in the Vault, the Comics library or the Files app stays yours to open and move out, even without Pro.")
            }

            Section {
                status
            } footer: {
                trialTerms
            }

            Section {
                Button("Restore Purchase") { Task { await store.restore() } }
            }
        }
        .navigationTitle("Pro")
        .toolbar {
            if showsClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .task { await store.load() }
        // As a sheet this screen shows purchase messages itself; when pushed from About, About shows them.
        .alert("UnboxR",
               isPresented: Binding(get: { showsClose && store.lastMessage != nil }, set: { if !$0 { store.lastMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.lastMessage ?? "")
        }
    }

    @ViewBuilder
    private var status: some View {
        if store.ownsPro {
            Label("Pro is unlocked. Thank you!", systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green)
        } else {
            if store.isTrialActive {
                Label("Pro trial: \(store.trialDaysLeft) days left", systemImage: "clock")
            } else if store.trialStart == nil, store.canOfferTrial {
                Button {
                    if let trial = store.trial { Task { await store.buy(trial) } }
                } label: {
                    Text("Start \(Store.trialDays)-Day Free Trial")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } else if store.trialEnded {
                Label("Your free trial has ended.", systemImage: "clock.badge.xmark")
                    .foregroundStyle(.secondary)
            }

            if let price = store.proPrice {
                Button {
                    if let pro = store.pro { Task { await store.buy(pro) } }
                } label: {
                    Text("Unlock Pro for \(price)")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else if store.isLoading {
                Text("Loading…")
                    .foregroundStyle(.secondary)
            } else {
                Text("Couldn't load the price from the App Store. Check your internet connection and try again.")
                    .foregroundStyle(.secondary)
                Button("Try Again") { Task { await store.load() } }
            }
        }
    }

    /// The trial terms Apple requires before the trial starts.
    @ViewBuilder
    private var trialTerms: some View {
        if !store.ownsPro && store.trialStart == nil && store.canOfferTrial {
            if let price = store.proPrice {
                Text("The free trial gives you every Pro feature for \(Store.trialDays) days. It costs nothing and doesn't renew. When it ends, you can't add new files to the Pro features above unless you unlock Pro with a one-time payment of \(price). Files you already added stay available, and extracting archives stays free.")
            } else {
                Text("The free trial gives you every Pro feature for \(Store.trialDays) days. It costs nothing and doesn't renew. When it ends, you can't add new files to the Pro features above unless you unlock Pro with a one-time payment. Files you already added stay available, and extracting archives stays free.")
            }
        }
    }
}

extension View {
    /// Presents the Pro screen as a sheet. Pro-only buttons check `Store.shared.isPro`
    /// and set `isPresented` to true when it's false.
    func proSheet(isPresented: Binding<Bool>) -> some View {
        sheet(isPresented: isPresented) {
            NavigationStack { ProView(showsClose: true) }
        }
    }
}
