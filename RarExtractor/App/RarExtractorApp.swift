import SwiftUI
import UniformTypeIdentifiers

@main
struct RarExtractorApp: App {
    @State private var router = AppRouter()

    init() {
        // Clear scratch copies left behind if the app was closed mid-session.
        ExtractionStore.clearScratch()
        BackgroundActivity.registerHandlers()
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(router)
                // Fires when the user taps an archive in Files/Mail/Safari and picks "RAR Extractor".
                .onOpenURL { url in
                    router.open([url])
                }
        }
    }
}

/// Which archive (if any) is open right now.
@MainActor
@Observable
final class AppRouter {
    var openedArchive: OpenedArchive?

    func open(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        openedArchive = OpenedArchive(urls: urls)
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
                                   "cbr", "cbz", "cb7", "cbt"]

    static func isArchive(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return all.contains(ext) || url.lastPathComponent.lowercased().range(of: #"\.r\d{2,3}$"#, options: .regularExpression) != nil
    }
}
