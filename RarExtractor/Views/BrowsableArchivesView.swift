import SwiftUI

/// Archives the user can browse inside the Files app (Locations › RAR Extractor),
/// without extracting them.
struct BrowsableArchivesView: View {
    @Environment(\.openURL) private var openURL
    @Environment(AppRouter.self) private var router
    @State private var names: [String] = []

    var body: some View {
        Group {
            if !FileProviderBridge.isAvailable {
                ContentUnavailableView {
                    Label("Not Available in This Install", systemImage: "externaldrive.badge.xmark")
                } description: {
                    Text("Browsing archives in the Files app needs an App Group, which this sideloaded copy doesn't have. It works in App Store and TestFlight builds.")
                }
            } else if names.isEmpty {
                ContentUnavailableView {
                    Label("Browse Archives in Files", systemImage: "externaldrive.connected.to.line.below")
                } description: {
                    Text("Open an archive and tap “Show in Files App”. It then appears under Files › Browse › RAR Extractor, where any app can open the files inside without extracting.")
                }
            } else {
                List {
                    Section {
                        ForEach(names, id: \.self) { name in
                            Label(name, systemImage: "archivebox.fill")
                        }
                        .onDelete { offsets in
                            for index in offsets { FileProviderBridge.remove(names[index]) }
                            reload()
                        }
                    } footer: {
                        Text("Shown in Files › Browse › RAR Extractor. Swipe to remove one.")
                    }
                    Section {
                        Button("Open the Files App", systemImage: "folder") {
                            if let url = URL(string: "shareddocuments://") { openURL(url) }
                        }
                    }
                }
            }
        }
        .navigationTitle("In the Files App")
        .onAppear(perform: reload)
        .onChange(of: router.refreshToken) { _, _ in reload() }
    }

    private func reload() {
        names = FileProviderBridge.archiveNames()
    }
}
