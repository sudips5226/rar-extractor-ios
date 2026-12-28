import SwiftUI

struct SettingsView: View {
    @AppStorage(AppSettings.Key.saveLocation) private var saveLocation = AppSettings.SaveLocation.appFolder.rawValue
    @AppStorage(AppSettings.Key.createFolder) private var createFolder = true
    @AppStorage(AppSettings.Key.conflict) private var conflict = ConflictPolicy.keepBoth.rawValue
    @AppStorage(AppSettings.Key.unpackNested) private var unpackNested = false
    @AppStorage(AppSettings.Key.deleteAfterExtract) private var deleteAfterExtract = false
    @AppStorage(AppSettings.Key.openWhenDone) private var openWhenDone = false
    @AppStorage(AppSettings.Key.hasSeenWelcome) private var hasSeenWelcome = true
    @AppStorage(AppSettings.Key.compressInBackground) private var compressInBackground = true
    @AppStorage(AppSettings.Key.appLanguage) private var appLanguage = ""
    @State private var languageChanged = false
    @State private var showHelp = false
    @State private var store = Store.shared
    @State private var rememberedFolder = FolderBookmark.load()
    @State private var connected = ConnectedFolders.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Extract All saves to", selection: $saveLocation) {
                        Text("UnboxR folder").tag(AppSettings.SaveLocation.appFolder.rawValue)
                        Text("Last folder I picked").tag(AppSettings.SaveLocation.lastFolder.rawValue)
                        Text("Ask every time").tag(AppSettings.SaveLocation.ask.rawValue)
                    }
                    Toggle("New folder for each archive", isOn: $createFolder)
                    if !createFolder {
                        Picker("If a file already exists", selection: $conflict) {
                            Text("Keep both").tag(ConflictPolicy.keepBoth.rawValue)
                            Text("Replace").tag(ConflictPolicy.replace.rawValue)
                            Text("Skip").tag(ConflictPolicy.skip.rawValue)
                        }
                    }
                } header: {
                    Text("Where files go")
                } footer: {
                    Text(createFolder
                         ? "Each archive gets its own folder, named after it, so nothing is ever overwritten."
                         : "Files go straight into the folder you extract to.")
                }

                Section("After extracting") {
                    Toggle("Also unpack archives inside", isOn: $unpackNested)
                    Toggle("Open the folder", isOn: $openWhenDone)
                    Toggle("Delete the original archive", isOn: $deleteAfterExtract)
                }

                Section {
                    Toggle("Keep compressing in the background", isOn: $compressInBackground)
                } header: {
                    Text("Compressing")
                } footer: {
                    Text(compressInBackground
                         ? "Compressing keeps going when you switch to another app."
                         : "Compressing pauses when you switch to another app and picks up again when you come back.")
                }

                Section {
                    if let folder = rememberedFolder {
                        LabeledContent("Remembered folder", value: folder.lastPathComponent)
                        Button("Forget This Folder", role: .destructive) {
                            FolderBookmark.clear()
                            rememberedFolder = nil
                        }
                    } else {
                        Text("No folder remembered yet. Use “Extract to…” once and it'll appear here.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Extract to…")
                }

                Section {
                    ForEach(connected.folders) { folder in
                        Label(folder.name, systemImage: folder.symbol)
                    }
                    .onDelete { offsets in
                        for index in offsets.sorted(by: >) {
                            connected.remove(connected.folders[index].id)
                        }
                    }
                    .onMove { connected.move(from: $0, to: $1) }
                } header: {
                    Text("Sidebar folders")
                } footer: {
                    Text(connected.folders.isEmpty
                         ? "Use “Add Folder…” in the sidebar to add a folder from iCloud Drive, On My iPhone, a USB drive or a cloud app that allows it. Google Drive doesn't let apps pick its folders."
                         : "Swipe to remove. Removing only takes it off the sidebar; nothing is deleted.")
                }

                Section {
                    Picker("Language", selection: $appLanguage) {
                        Text("Same as iPhone").tag("")
                        ForEach(AppLanguage.choices) { choice in
                            Text(verbatim: choice.name).tag(choice.code)
                        }
                    }
                    .onChange(of: appLanguage) { _, code in
                        AppLanguage.apply(code)
                        languageChanged = true
                    }
                } header: {
                    Text("Language")
                } footer: {
                    Text("Takes effect the next time UnboxR opens. The share sheet and widgets follow your iPhone's language.")
                }

                if store.isTestBuild {
                    Section {
                        Toggle("Preview as Free User", isOn: Binding(get: { store.previewAsFreeUser },
                                                                    set: { store.previewAsFreeUser = $0 }))
                    } header: {
                        Text("Testing (TestFlight only)")
                    } footer: {
                        Text("Locks the Pro features again so you can check what free users see, even after a test purchase. Never shown in the App Store version.")
                    }
                }

                Section("Help") {
                    NavigationLink {
                        HelpView()
                    } label: {
                        Label("How to Use UnboxR", systemImage: "questionmark.circle")
                    }
                    Button("Show Welcome Tour", systemImage: "sparkles") {
                        hasSeenWelcome = false
                        dismiss()
                    }
                    Button("Contact Support", systemImage: "envelope") {
                        if let url = Feedback.url { openURL(url) }
                    }
                    Link(destination: AppLinks.privacyPolicy) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    NavigationLink {
                        AboutView(embedded: true)
                    } label: {
                        Label("About & Support the App", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Language Changed", isPresented: $languageChanged) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Close UnboxR and open it again to see the new language. To close it, swipe up from the bottom of the screen, pause, then swipe UnboxR away.")
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
