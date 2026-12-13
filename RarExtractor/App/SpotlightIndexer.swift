import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// Makes extracted files findable from the iPhone's Spotlight search.
enum SpotlightIndexer {
    static let domain = "extracted-files"

    /// Rebuilds the index from what's in the app's folder (cheap; runs in the background).
    static func reindexAll() {
        Task.detached(priority: .utility) {
            let root = ExtractionStore.documents.standardizedFileURL.path
            var items: [CSSearchableItem] = []
            let walker = FileManager.default.enumerator(at: ExtractionStore.documents,
                                                        includingPropertiesForKeys: [.isDirectoryKey],
                                                        options: [.skipsHiddenFiles])
            while let url = walker?.nextObject() as? URL, items.count < 5000 {
                if url.lastPathComponent == "Inbox" {
                    walker?.skipDescendants()
                    continue
                }
                let path = url.standardizedFileURL.path
                guard path.count > root.count + 1 else { continue }
                let relative = String(path.dropFirst(root.count + 1))
                let isDirectory = url.isDirectory
                let type = isDirectory ? UTType.folder : (UTType(filenameExtension: url.pathExtension) ?? .data)
                let attributes = CSSearchableItemAttributeSet(contentType: type)
                attributes.title = url.lastPathComponent
                let parent = (relative as NSString).deletingLastPathComponent
                attributes.contentDescription = parent.isEmpty ? "RAR Extractor" : "RAR Extractor › \(parent)"
                items.append(CSSearchableItem(uniqueIdentifier: relative, domainIdentifier: domain, attributeSet: attributes))
            }
            let index = CSSearchableIndex.default()
            index.deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in
                index.indexSearchableItems(items) { _ in }
            }
        }
    }

    /// The file a Spotlight result points to.
    static func url(for identifier: String) -> URL {
        ExtractionStore.documents.appendingPathComponent(identifier)
    }
}
