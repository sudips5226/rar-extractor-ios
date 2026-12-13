import Foundation

/// The last few extractions, shared with the home-screen widget through the App Group.
struct RecentExtraction: Codable, Hashable, Identifiable {
    var id: String { folderName + "\(date.timeIntervalSince1970)" }
    let name: String
    let folderName: String
    let fileCount: Int
    let date: Date
}

enum RecentStore {
    private static var fileURL: URL? {
        AppGroup.container?.appendingPathComponent("recent-extractions.json")
    }

    static func load() -> [RecentExtraction] {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([RecentExtraction].self, from: data)) ?? []
    }

    static func record(_ item: RecentExtraction) {
        guard let url = fileURL else { return }
        var items = load().filter { $0.folderName != item.folderName }
        items.insert(item, at: 0)
        if let data = try? JSONEncoder().encode(Array(items.prefix(10))) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
