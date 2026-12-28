import SwiftUI

struct AboutView: View {
    /// true when pushed inside Settings (no own navigation stack / Done button).
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @State private var store = Store.shared

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private var licenses: String {
        guard let url = Bundle.main.url(forResource: "Licenses", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }

    var body: some View {
        if embedded {
            content
        } else {
            NavigationStack {
                content
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        }
    }

    private var content: some View {
            List {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "archivebox.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.white)
                            .frame(width: 84, height: 84)
                            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 20))
                        Text("UnboxR").font(.title2.bold())
                        Text("Version \(version)").font(.subheadline).foregroundStyle(.secondary)
                        Text("Free. No ads. No tracking.").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                Section("What it can do") {
                    Label("RAR (incl. multi-part & passwords), ZIP, 7z, TAR, GZ, BZ2, XZ", systemImage: "archivebox")
                    Label("Extract straight into the Files app or any folder", systemImage: "folder")
                    Label("Preview files without extracting", systemImage: "eye")
                    Label("Read CBR / CBZ comics", systemImage: "book")
                    Label("Create ZIP, 7z and TAR.GZ archives", systemImage: "doc.zipper")
                    Label("Share sheet: Extract", systemImage: "square.and.arrow.up")
                    Label("Shortcuts: Extract Archive", systemImage: "square.2.layers.3d")
                }

                Section {
                    NavigationLink {
                        HelpView()
                    } label: {
                        Label("How to Use UnboxR", systemImage: "questionmark.circle")
                    }
                    Link(destination: AppLinks.privacyPolicy) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    Link(destination: URL(string: "https://github.com/sudips5226/rar-extractor-ios")!) {
                        Label("Source code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }

                if Store.tipsEnabled {
                    Section {
                        if store.tips.isEmpty {
                            Text(store.isLoading ? "Loading…" : "Tips will appear here once the app is on the App Store.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(store.tips, id: \.id) { tip in
                                Button {
                                    Task { await store.buy(tip) }
                                } label: {
                                    HStack {
                                        Text(tip.displayName)
                                        Spacer()
                                        Text(tip.displayPrice).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Support the App")
                    } footer: {
                        Text("Extracting archives in UnboxR is free, with no ads. A tip helps cover the developer account that keeps it on the App Store.")
                    }
                }

                if Store.paywallEnabled {
                    Section {
                        NavigationLink {
                            ProView()
                        } label: {
                            Label(store.ownsPro ? "UnboxR Pro (unlocked)" : "UnboxR Pro", systemImage: "star.fill")
                        }
                    }
                }

                Section("Open-source licenses") {
                    Text("RAR decompression uses the unRAR source code by Alexander Roshal. It may not be used to recreate the RAR compression algorithm.")
                        .font(.footnote)
                    NavigationLink("View all licenses") {
                        ScrollView {
                            Text(licenses)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .padding()
                        }
                        .navigationTitle("Licenses")
                        .navigationBarTitleDisplayMode(.inline)
                    }
                }
            }
            .task { await store.load() }
            .alert("UnboxR",
                   isPresented: Binding(get: { store.lastMessage != nil }, set: { if !$0 { store.lastMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.lastMessage ?? "")
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
    }
}
