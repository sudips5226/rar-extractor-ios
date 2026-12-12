import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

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
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "archivebox.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.white)
                            .frame(width: 84, height: 84)
                            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 20))
                        Text("RAR Extractor").font(.title2.bold())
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
                    Label("Compress files and folders to ZIP", systemImage: "doc.zipper")
                    Label("Share sheet: Extract", systemImage: "square.and.arrow.up")
                    Label("Shortcuts: Extract Archive", systemImage: "square.2.layers.3d")
                }

                Section {
                    Link(destination: URL(string: "https://github.com/sudips5226/rar-extractor-ios")!) {
                        Label("Source code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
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
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
