import SwiftUI
import UniformTypeIdentifiers

@main
struct RarExtractorApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Clear scratch copies left behind if the app was closed mid-session.
        ExtractionStore.clearScratch()
        BackgroundActivity.registerHandlers()
    }

    var body: some Scene {
        // Each window (iPad / Stage Manager) gets its own root and router.
        WindowGroup {
            RootView()
        }

        // "Open in New Window" for an archive (iPad).
        WindowGroup(id: "archive", for: URL.self) { $url in
            if let url {
                ArchiveWindow(url: url)
            }
        }
    }
}

/// An archive shown in its own window.
private struct ArchiveWindow: View {
    let url: URL
    @State private var router = AppRouter()
    @State private var vault = VaultLock()

    var body: some View {
        ArchiveView(urls: [url])
            .environment(router)
            .environment(vault)
    }
}

/// What's open in this window.
@MainActor
@Observable
final class AppRouter {
    var openedArchive: OpenedArchive?
    var showBatch = false
    /// A file to show with Quick Look (e.g. opened from Spotlight).
    var previewFile: URL?
    var batchURLs: [URL] = []
    /// Bumped when something on disk changed and lists should reload.
    var refreshToken = 0

    func open(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        openedArchive = OpenedArchive(urls: urls)
    }

    func startBatch(_ urls: [URL]) {
        batchURLs = urls
        showBatch = true
    }

    func refresh() {
        refreshToken += 1
    }
}

struct OpenedArchive: Identifiable {
    let id = UUID()
    let urls: [URL]
}

extension UTType {
    /// Declared in Info.plist under UTImportedTypeDeclarations.
    static let rarArchive = UTType(importedAs: "com.rarlab.rar-archive")
}

/// File extensions the app can open.
enum ArchiveExtensions {
    static let all: Set<String> = ["rar", "zip", "7z", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz",
                                   "cbr", "cbz", "cb7", "cbt", "iso", "cab", "lzh", "lha", "xar", "cpio", "deb"]

    static func isArchive(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return all.contains(ext) || url.lastPathComponent.lowercased().range(of: #"\.r\d{2,3}$"#, options: .regularExpression) != nil
    }
}
