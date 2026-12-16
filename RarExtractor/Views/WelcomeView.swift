import SwiftUI
import UniformTypeIdentifiers

/// A short tour shown on first launch (and from Settings › Show Welcome Tour).
struct WelcomeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @AppStorage(AppSettings.Key.compressInBackground) private var compressInBackground = true
    @State private var folders = ConnectedFolders.shared
    @State private var pickingDownloads = false
    @State private var downloadsError: String?

    private struct Page: Identifiable {
        let id: Int
        let symbol: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
    }

    private let pages: [Page] = [
        Page(id: 0, symbol: "archivebox.fill", title: "Welcome to UnboxR",
             text: "Open RAR, ZIP, 7z and more. Free, with no ads and no tracking."),
        Page(id: 1, symbol: "folder.fill", title: "Your files, in the Files app",
             text: "Extracted files appear in Files › On My iPhone › UnboxR. Or pick any folder, like iCloud Drive or Downloads."),
        Page(id: 2, symbol: "square.and.arrow.up.fill", title: "Extract from anywhere",
             text: "In Files, Mail or Safari, tap Share › Extract to unpack without even opening the app."),
        Page(id: 3, symbol: "square.stack.3d.up.fill", title: "Multi-part archives",
             text: "For part1.rar, part2.rar… or .001, .002…, keep the parts in one folder and tap any one of them. UnboxR finds the rest."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages) { item in
                    VStack(spacing: 22) {
                        Spacer()
                        Image(systemName: item.symbol)
                            .font(.system(size: 64))
                            .foregroundStyle(.white)
                            .frame(width: 128, height: 128)
                            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 30))
                            .accessibilityHidden(true)
                        Text(item.title)
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                        Text(item.text)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Spacer()
                        Spacer()
                    }
                    .tag(item.id)
                }
                setupPage
                    .tag(setupPageID)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < setupPageID {
                    withAnimation { page += 1 }
                } else {
                    dismiss()
                }
            } label: {
                Text(page < setupPageID ? "Next" : "Get Started")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)

            // Skip goes to the setup page, so everyone sees the choice there.
            Button("Skip") { withAnimation { page = setupPageID } }
                .padding(.vertical, 14)
                .opacity(page < setupPageID ? 1 : 0)
        }
        .interactiveDismissDisabled()
        .fileImporter(isPresented: $pickingDownloads, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            if !folders.add(url) {
                downloadsError = String(localized: "iOS didn't allow access to that folder. You can add it later with Add Folder.")
            }
        }
        .alert("UnboxR", isPresented: Binding(get: { downloadsError != nil }, set: { if !$0 { downloadsError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(downloadsError ?? "")
        }
    }

    private var hasDownloads: Bool {
        folders.folders.contains { $0.name.localizedCaseInsensitiveContains("Download") }
    }

    /// Safari saves downloads to Downloads, so adding it once makes new archives show up in UnboxR.
    /// iOS doesn't let apps ask for that folder directly: the user picks it once, and access stays.
    private var downloadsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if hasDownloads {
                Label("Downloads folder added", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
            } else {
                Button {
                    pickingDownloads = true
                } label: {
                    Label("Add Your Downloads Folder", systemImage: "arrow.down.circle")
                        .font(.headline)
                }
                Text("Safari saves files there. Choose iCloud Drive › Downloads (or On My iPhone › Downloads), then tap Open.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 24)
    }

    /// The last page: a choice the user makes once, changeable later in Settings.
    private var setupPageID: Int { pages.count }

    private var setupPage: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "gearshape.fill")
                .font(.system(size: 64))
                .foregroundStyle(.white)
                .frame(width: 128, height: 128)
                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 30))
                .accessibilityHidden(true)
            Text("Before you start")
                .font(.title.bold())
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Keep compressing in the background", isOn: $compressInBackground)
                    .font(.headline)
                Text(compressInBackground
                     ? "Compressing keeps going when you switch to another app."
                     : "Compressing pauses when you switch to another app and picks up again when you come back.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(18)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 24)
            downloadsCard
            Text("You can change these any time in Settings and the sidebar.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Spacer()
        }
    }
}
