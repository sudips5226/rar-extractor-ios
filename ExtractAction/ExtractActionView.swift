import SwiftUI

/// The sheet shown when the user taps Share › Extract on an archive.
struct ExtractActionView: View {
    @Bindable var model: ExtractActionModel

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Extract")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(model.isDone ? "Done" : "Cancel") { model.close() }
                            .disabled(model.isExtracting)
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Reading archive…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
            ContentUnavailableView("Couldn't Extract", systemImage: "exclamationmark.triangle", description: Text(message))

        case .done(let folderName):
            ContentUnavailableView {
                Label("Extracted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } description: {
                Text("Your files are in the folder “\(folderName)”.")
            } actions: {
                Button("Done") { model.close() }
                    .buttonStyle(.borderedProminent)
            }

        case .ready, .extracting:
            readyView
        }
    }

    private var readyView: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "archivebox.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.name).font(.headline).lineLimit(2)
                        if let summary = model.summary {
                            Text("\(summary.format.displayName) · \(summary.fileCount) files · \(summary.formattedTotalSize)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if model.summary?.missingParts == true {
                    Label("Some parts are missing. Select all parts (part1, part2…) together before tapping Share.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            if model.needsPasswordToOpen || model.summary?.needsPassword == true {
                Section {
                    SecureField("Password", text: $model.password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .onSubmit { if model.needsPasswordToOpen { Task { await model.open() } } }
                    if model.needsPasswordToOpen {
                        Button("Unlock") { Task { await model.open() } }
                    }
                } header: {
                    Text("Password protected")
                } footer: {
                    if let error = model.passwordError {
                        Text(error).foregroundStyle(.red)
                    }
                }
            }

            if let summary = model.summary {
                Section("Contents") {
                    ForEach(summary.items.prefix(100)) { item in
                        Label {
                            HStack {
                                Text(item.path).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                if !item.isDirectory {
                                    Text(item.formattedSize).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: item.isDirectory ? "folder.fill" : "doc")
                        }
                    }
                    if summary.items.count > 100 {
                        Text("…and \(summary.items.count - 100) more").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if model.isExtracting {
                    ProgressView(value: model.progress) {
                        Text("Extracting…").font(.subheadline.weight(.semibold))
                    } currentValueLabel: {
                        Text(model.currentFile).lineLimit(1).truncationMode(.middle)
                    }
                } else {
                    Button {
                        model.chooseFolderAndExtract()
                    } label: {
                        Label("Extract to Folder…", systemImage: "folder.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.summary == nil)
                    Text("Pick where to save: iCloud Drive, Downloads, On My iPhone…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .background(.bar)
        }
    }
}
