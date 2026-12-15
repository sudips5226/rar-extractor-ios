import SwiftUI
import Observation

/// Runs compression jobs for the whole app, one after another, on a worker
/// thread. The UI stays free: people can keep browsing, previewing and
/// extracting while it works. Progress shows in a bar at the bottom of the
/// screen (see `CompressionBar`).
@MainActor
@Observable
final class CompressionManager {
    static let shared = CompressionManager()

    struct Job: Identifiable {
        let id = UUID()
        let urls: [URL]
        let format: ZipCreator.Format
        /// "Compressing…" or "Encrypting…"
        let title: String
        /// What's being compressed, for the bar and Live Activity.
        let name: String
        /// The folder the user was in, to say where the archive went.
        let sourceFolder: URL
        /// Total size, measured before starting (for the time estimate).
        let size: CompressionEstimate.Size?
        /// Create Archive: the archive's name and the folder it goes in.
        /// nil = the usual "next to the original".
        var destination: (name: String, folder: URL)? = nil
    }

    /// A note for the user once a job ends (saved elsewhere, or failed).
    struct Message: Identifiable {
        let id = UUID()
        let text: String
        let isError: Bool
    }

    private(set) var current: Job?
    private(set) var progress: Double = 0
    private(set) var currentFile = ""
    private(set) var waiting: [Job] = []
    /// Whether the running job keeps going after switching apps.
    private(set) var runsInBackground = true
    private(set) var startedAt = Date()
    /// Seconds the running job was expected to take, from its size.
    private(set) var expectedSeconds: Double?
    var message: Message?
    /// Bumped when a job finishes, so folder lists reload.
    private(set) var finishedCount = 0

    @ObservationIgnored private var control: CompressionControl?

    var isBusy: Bool { current != nil }

    func enqueue(_ urls: [URL], as format: ZipCreator.Format, title: String, from folder: URL,
                 size: CompressionEstimate.Size? = nil) {
        guard let first = urls.first else { return }
        let name = urls.count == 1 ? first.lastPathComponent : String(localized: "\(urls.count) items")
        waiting.append(Job(urls: urls, format: format, title: title, name: name, sourceFolder: folder, size: size))
        startNext()
    }

    /// Create Archive (home screen): items picked anywhere, saved as `name` in `folder`.
    func enqueueCreate(_ urls: [URL], as format: ZipCreator.Format, named name: String, in folder: URL,
                       size: CompressionEstimate.Size? = nil) {
        guard !urls.isEmpty else { return }
        var title = String(localized: "Compressing…")
        if case .encryptedZip = format { title = String(localized: "Encrypting…") }
        waiting.append(Job(urls: urls, format: format, title: title, name: name, sourceFolder: folder,
                           size: size, destination: (name, folder)))
        startNext()
    }

    /// Stops the running job. Jobs waiting behind it still run.
    func cancelCurrent() {
        control?.cancel()
    }

    private func startNext() {
        guard current == nil, !waiting.isEmpty else { return }
        let job = waiting.removeFirst()
        let inBackground = AppSettings.compressInBackground
        let control = CompressionControl(pauseInBackground: !inBackground)
        self.control = control
        current = job
        progress = 0
        currentFile = ""
        runsInBackground = inBackground
        startedAt = Date()
        expectedSeconds = job.size.map { CompressionEstimate.seconds(for: $0, format: job.format) }

        if inBackground {
            BackgroundActivity.shared.begin(title: String(localized: "Compressing \(job.name)")) {
                control.cancel()
            }
        }

        let throttle = ProgressThrottle()
        let report: @Sendable (Double, String) -> Void = { [weak self] value, file in
            guard throttle.shouldSend(value) else { return }
            Task { @MainActor in
                guard let self, self.control === control else { return }
                self.progress = value
                if !file.isEmpty { self.currentFile = file }
                if inBackground { BackgroundActivity.shared.update(progress: value, file: file) }
            }
        }

        let urls = job.urls
        let format = job.format
        let destination = job.destination
        Task {
            var succeeded = false
            do {
                // .utility leaves the main thread and the rest of the app plenty of room.
                let result = try await Task.detached(priority: .utility) {
                    if let destination {
                        return try ZipCreator.create(urls, as: format, named: destination.name, in: destination.folder,
                                                     control: control, progress: report)
                    }
                    return try ZipCreator.compress(urls, as: format, control: control, progress: report)
                }.value
                succeeded = true
                // Learn this device's real speed (only from runs that weren't paused).
                if let size = job.size, !control.wasPaused {
                    CompressionEstimate.record(format: format, bytes: size.bytes,
                                               seconds: Date().timeIntervalSince(startedAt))
                }
                if job.destination != nil {
                    let place = job.sourceFolder.standardizedFileURL == ExtractionStore.documents.standardizedFileURL
                        ? String(localized: "Extracted Files") : job.sourceFolder.lastPathComponent
                    message = Message(text: String(localized: "Saved “\(result.archive.lastPathComponent)” in \(place)."),
                                      isError: false)
                } else if result.movedElsewhere {
                    message = Message(text: savedElsewhereText(result.archive, job: job), isError: false)
                }
            } catch {
                if !control.isCancelled {
                    message = Message(text: String(localized: "Couldn't create the archive: \(error.localizedDescription)"),
                                      isError: true)
                }
            }
            control.finish()
            if inBackground { BackgroundActivity.shared.end(success: succeeded) }
            self.control = nil
            current = nil
            finishedCount += 1
            startNext()
        }
    }

    private func savedElsewhereText(_ archive: URL, job: Job) -> String {
        let parent = archive.deletingLastPathComponent().standardizedFileURL
        let place: String
        if parent == job.sourceFolder.standardizedFileURL {
            place = String(localized: "this folder")
        } else if parent == ExtractionStore.documents.standardizedFileURL {
            place = String(localized: "Extracted Files")
        } else {
            place = parent.lastPathComponent
        }
        let original = job.urls.first?.lastPathComponent ?? ""
        return String(localized: "Saved “\(archive.lastPathComponent)” in \(place), because iOS doesn't let the app save next to “\(original)”.")
    }
}

/// The compression progress bar pinned to the bottom of the screen.
struct CompressionBar: View {
    @State private var manager = CompressionManager.shared

    var body: some View {
        if let job = manager.current {
            HStack(spacing: 12) {
                Image(systemName: "archivebox.fill")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(job.title)
                            .font(.subheadline.weight(.semibold))
                        Text(job.name)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(manager.progress, format: .percent.precision(.fractionLength(0)))
                            .font(.subheadline.monospacedDigit())
                    }
                    ProgressView(value: manager.progress)
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Button {
                    manager.cancelCurrent()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Cancel")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var caption: String {
        var parts: [String] = []
        if let remaining { parts.append(String(localized: "\(CompressionEstimate.describe(remaining)) left")) }
        if !manager.currentFile.isEmpty { parts.append(manager.currentFile) }
        if !manager.waiting.isEmpty { parts.append(String(localized: "\(manager.waiting.count) more waiting")) }
        if parts.isEmpty {
            parts.append(manager.runsInBackground
                         ? String(localized: "You can switch apps. Compressing keeps going.")
                         : String(localized: "Compressing pauses if you switch apps. Change this in Settings."))
        }
        return parts.joined(separator: " · ")
    }

    /// Time left: from the real speed once there's enough progress to judge,
    /// from the size-based estimate before that.
    private var remaining: Double? {
        let elapsed = Date().timeIntervalSince(manager.startedAt)
        let done = manager.progress
        if done >= 0.03 && elapsed >= 3 {
            return elapsed * (1 - done) / done
        }
        return manager.expectedSeconds.map { max($0 - elapsed, 0) }
    }
}
