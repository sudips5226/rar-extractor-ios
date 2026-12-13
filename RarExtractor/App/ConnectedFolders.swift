import Foundation
import Observation

/// Folders the user added to the sidebar: Google Drive, OneDrive, iCloud Drive,
/// a USB drive… anything the Files app can show.
///
/// No sign-in: the user picks the folder once in Apple's folder picker and iOS
/// hands us a security-scoped bookmark, which keeps permission across launches.
/// The cloud provider's own app (Google Drive, OneDrive) does the downloading
/// and uploading in the background.
@MainActor
@Observable
final class ConnectedFolders {
    static let shared = ConnectedFolders()

    struct Folder: Codable, Identifiable, Hashable {
        let id: UUID
        var name: String
        var bookmark: Data
        /// Lives in the cloud (iCloud Drive and some providers say so).
        var isCloud: Bool?

        var symbol: String { isCloud == true ? "cloud" : "folder" }
    }

    private(set) var folders: [Folder] = []

    private static let key = "connectedFolders"
    /// URLs we've resolved and started security-scoped access for. Access stays
    /// open while the app runs so browsing, opening and extracting just work.
    @ObservationIgnored private var resolved: [UUID: URL] = [:]

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Folder].self, from: data) {
            folders = saved
        }
    }

    /// Adds a folder picked in the folder picker. Returns false if iOS
    /// wouldn't let us keep access to it.
    @discardableResult
    func add(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else {
            return false
        }
        if let existing = folders.firstIndex(where: { resolve($0.id)?.standardizedFileURL == url.standardizedFileURL }) {
            folders[existing].bookmark = data
        } else {
            let cloud = (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) ?? false
            folders.append(Folder(id: UUID(), name: url.lastPathComponent, bookmark: data, isCloud: cloud))
        }
        save()
        return true
    }

    func remove(_ id: UUID) {
        if let url = resolved.removeValue(forKey: id) {
            url.stopAccessingSecurityScopedResource()
        }
        folders.removeAll { $0.id == id }
        save()
    }

    func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = trimmed
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        folders.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func folder(_ id: UUID) -> Folder? {
        folders.first { $0.id == id }
    }

    /// The folder's URL with access already granted, or nil if the folder is
    /// gone (deleted, or the provider app was removed/signed out).
    func resolve(_ id: UUID) -> URL? {
        if let url = resolved[id] {
            if FileManager.default.fileExists(atPath: url.path) { return url }
            url.stopAccessingSecurityScopedResource()
            resolved[id] = nil
        }
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return nil }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: folders[index].bookmark,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return nil }
        _ = url.startAccessingSecurityScopedResource()
        if isStale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            folders[index].bookmark = fresh
            save()
        }
        resolved[id] = url
        return url
    }

    private func save() {
        if let data = try? JSONEncoder().encode(folders) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
