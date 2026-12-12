import Foundation

/// Remembers the last folder picked with "Extract to…" (iCloud Drive, Downloads…)
/// so next time it's one tap. Uses a security-scoped bookmark, which keeps
/// permission to that folder across app launches.
enum FolderBookmark {
    private static let key = "lastExtractFolderBookmark"

    static func save(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func load() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            clear()
            return nil
        }
        if isStale { save(url) }
        return url
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
