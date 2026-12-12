import SwiftUI
import UniformTypeIdentifiers

@main
struct RarExtractorApp: App {
    @State private var router = AppRouter()

    init() {
        // Clear scratch copies left behind if the app was closed mid-session.
        try? FileManager.default.removeItem(at: ExtractionStore.incoming)
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(router)
                // Fires when the user taps a .rar in Files/Mail/Safari and picks "RAR Extractor".
                .onOpenURL { url in
                    router.open(url)
                }
        }
    }
}

/// Which archive (if any) is open right now.
@MainActor
@Observable
final class AppRouter {
    var openedArchive: OpenedArchive?

    func open(_ url: URL) {
        openedArchive = OpenedArchive(url: url)
    }
}

struct OpenedArchive: Identifiable {
    let id = UUID()
    let url: URL
}

extension UTType {
    /// Declared in Info.plist under UTImportedTypeDeclarations.
    static let rarArchive = UTType(importedAs: "com.rarlab.rar-archive")
}
