import UIKit
import SwiftUI
import QuickLook

/// Quick Look preview for archives: long-press (or tap) a .rar / .zip / .7z in the
/// Files app to see what's inside without extracting.
final class PreviewViewController: UIViewController, QLPreviewingController {
    private var source: ArchiveSource?

    deinit {
        source?.discard()
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var content = PreviewContent(name: ArchiveFormat.baseName(of: url.lastPathComponent))
            var source: ArchiveSource?
            do {
                let opened = try ArchiveImporter.makeSource(from: [url])
                source = opened
                content.name = opened.displayName
                let summary = try ArchiveEngine.open(opened, password: nil)
                content.summary = summary
                if summary.looksLikeComic, let first = summary.imagePages.first,
                   (first.size ?? 0) <= ImageDownsampler.maxCoverEntryBytes,
                   let data = try? ArchiveEngine.data(opened, password: nil, id: first.id) {
                    content.cover = ImageDownsampler.image(from: data, maxPixels: 900)
                }
            } catch ArchiveError.passwordRequired, ArchiveError.wrongPassword {
                content.locked = true
            } catch {
                content.error = error.localizedDescription
            }

            DispatchQueue.main.async {
                self.source = source
                self.show(content)
                handler(nil)
            }
        }
    }

    private func show(_ content: PreviewContent) {
        let host = UIHostingController(rootView: ArchivePreviewView(content: content))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)
    }
}

struct PreviewContent {
    var name: String
    var summary: ArchiveSummary?
    var cover: UIImage?
    var locked = false
    var error: String?
}

struct ArchivePreviewView: View {
    let content: PreviewContent

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    if let cover = content.cover {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: content.locked ? "lock.fill" : "archivebox.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 64)
                            .background(Color.purple.gradient, in: RoundedRectangle(cornerRadius: 14))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(content.name).font(.headline).lineLimit(3)
                        if let summary = content.summary {
                            Text("\(summary.format.displayName) · \(summary.fileCount) files · \(summary.formattedTotalSize)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if summary.needsPassword {
                                Label("Password protected", systemImage: "lock.fill")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        } else if content.locked {
                            Text("Password protected. Open it in UnboxR to see what's inside.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else if let error = content.error {
                            Text(error).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            if let summary = content.summary {
                Section("Contents") {
                    ForEach(summary.items.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }.prefix(300)) { item in
                        HStack {
                            Image(systemName: item.isDirectory ? "folder.fill" : "doc")
                                .foregroundStyle(item.isDirectory ? Color.accentColor : Color.secondary)
                                .frame(width: 22)
                            Text(item.path).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if !item.isDirectory {
                                Text(item.formattedSize).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if summary.items.count > 300 {
                        Text("…and \(summary.items.count - 300) more").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
