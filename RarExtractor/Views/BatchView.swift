import SwiftUI

/// Extract many archives in one go.
struct BatchView: View {
    let initialURLs: [URL]

    @State private var model = BatchViewModel()
    @State private var importer: Importer?
    @Environment(\.dismiss) private var dismiss

    enum Importer { case files, folder }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Save to") {
                        Menu(model.destination?.lastPathComponent ?? "RAR Extractor folder") {
                            Button("RAR Extractor folder") { model.destination = nil }
                            Button("Choose Folder…") { importer = .folder }
                        }
                    }
                    SecureField("Password for protected archives (optional)", text: $model.password)
                        .textContentType(.password)
                } footer: {
                    Text("Multi-part RARs are grouped automatically. Protected archives that need a different password are skipped.")
                }
                .disabled(model.isRunning)

                Section("Archives (\(model.jobs.count))") {
                    ForEach(model.jobs) { job in
                        JobRow(job: job)
                    }
                    .onDelete { model.remove(at: $0) }
                    Button("Add Archives…", systemImage: "plus") { importer = .files }
                        .disabled(model.isRunning)
                }
            }
            .navigationTitle("Batch Extract")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.isRunning ? "Stop" : "Close") {
                        if model.isRunning { model.cancel() } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") { model.start() }
                        .disabled(model.isRunning || !model.hasWaitingJobs)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if model.isRunning || model.finishedCount > 0 {
                    HStack {
                        if model.isRunning {
                            ProgressView()
                            Text("Extracting… you can switch apps.")
                        } else {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            Text("\(model.finishedCount) of \(model.jobs.count) extracted")
                            Spacer()
                            Button("Clear Done") { model.clearFinished() }
                        }
                    }
                    .font(.subheadline)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(.bar)
                }
            }
            .fileImporter(
                isPresented: Binding(get: { importer != nil }, set: { if !$0 { importer = nil } }),
                allowedContentTypes: importer == .folder ? [.folder] : [.data],
                allowsMultipleSelection: importer == .files
            ) { result in
                let mode = importer
                importer = nil
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                if mode == .folder {
                    model.destination = urls[0]
                } else {
                    model.add(urls)
                }
            }
            .onAppear {
                if model.jobs.isEmpty { model.add(initialURLs) }
            }
            .interactiveDismissDisabled(model.isRunning)
        }
    }
}

private struct JobRow: View {
    let job: BatchViewModel.Job

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.name).lineLimit(1)
                switch job.status {
                case .waiting:
                    Text(job.urls.count > 1 ? "\(job.urls.count) parts · waiting" : "Waiting")
                        .font(.caption).foregroundStyle(.secondary)
                case .extracting(let value):
                    ProgressView(value: value)
                case .done(let folder):
                    Text("Saved to “\(folder)”").font(.caption).foregroundStyle(.secondary)
                case .needsPassword:
                    Text("Needs a password").font(.caption).foregroundStyle(.orange)
                case .failed(let message):
                    Text(message).font(.caption).foregroundStyle(.red).lineLimit(2)
                }
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch job.status {
        case .waiting: Image(systemName: "archivebox").foregroundStyle(.secondary)
        case .extracting: Image(systemName: "arrow.down.circle").foregroundStyle(Color.accentColor)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .needsPassword: Image(systemName: "lock.fill").foregroundStyle(.orange)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
    }
}
