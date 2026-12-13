import UIKit
import Observation

/// Downloads archives from a link. Uses a background session, so downloads keep
/// going when you switch apps or lock the phone.
@MainActor
@Observable
final class DownloadManager {
    static let shared = DownloadManager()

    struct Download: Identifiable {
        enum Status: Equatable {
            case downloading(Double)
            case done(URL)
            case failed(String)
        }
        let id: Int            // URLSessionTask identifier
        let source: URL
        var name: String
        var status: Status
    }

    var downloads: [Download] = []
    /// Set when an archive finished downloading; the UI opens it.
    var readyToOpen: URL?

    @ObservationIgnored private var session: URLSession!
    @ObservationIgnored private let delegate = DownloadDelegate()
    @ObservationIgnored var backgroundCompletion: (() -> Void)?

    static var folder: URL {
        let folder = ExtractionStore.documents.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private init() {
        let id = (Bundle.main.bundleIdentifier ?? "RarExtractor") + ".downloads"
        let configuration = URLSessionConfiguration.background(withIdentifier: id)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        delegate.manager = self
        // Pick up downloads that were running when the app was last closed.
        session.getAllTasks { tasks in
            let snapshot = tasks.compactMap { task -> (Int, URL)? in
                guard let url = task.originalRequest?.url else { return nil }
                return (task.taskIdentifier, url)
            }
            Task { @MainActor in
                for (id, url) in snapshot where !self.downloads.contains(where: { $0.id == id }) {
                    self.downloads.append(Download(id: id, source: url, name: url.lastPathComponent, status: .downloading(0)))
                }
            }
        }
    }

    /// Accepts "https://…" (adds https:// if missing). Returns false for unusable text.
    @discardableResult
    func start(_ text: String) -> Bool {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.lowercased().hasPrefix("http") { trimmed = "https://" + trimmed }
        guard let url = URL(string: trimmed), let host = url.host, host.contains(".") else { return false }
        let task = session.downloadTask(with: url)
        downloads.insert(Download(id: task.taskIdentifier, source: url,
                                  name: url.lastPathComponent.isEmpty ? host : url.lastPathComponent,
                                  status: .downloading(0)), at: 0)
        task.resume()
        return true
    }

    func cancel(_ id: Int) {
        session.getAllTasks { tasks in
            tasks.first { $0.taskIdentifier == id }?.cancel()
        }
        downloads.removeAll { $0.id == id }
    }

    func clearFinished() {
        downloads.removeAll {
            if case .downloading = $0.status { return false }
            return true
        }
    }

    // Called by the delegate (on the main actor).
    fileprivate func progress(_ id: Int, _ value: Double, name: String?) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[index].status = .downloading(value)
        if let name { downloads[index].name = name }
    }

    fileprivate func finished(_ id: Int, file: URL) {
        if let index = downloads.firstIndex(where: { $0.id == id }) {
            downloads[index].status = .done(file)
            downloads[index].name = file.lastPathComponent
        }
        if ArchiveExtensions.isArchive(file)
            || ArchiveFormat.detect(fileAt: file, originalName: file.lastPathComponent) != nil {
            readyToOpen = file
        }
    }

    fileprivate func failed(_ id: Int, message: String) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[index].status = .failed(message)
    }

    fileprivate func allEventsDelivered() {
        backgroundCompletion?()
        backgroundCompletion = nil
    }
}

/// URLSession callbacks arrive on a background queue; the finished file must be
/// moved before the callback returns, then the manager is told on the main actor.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    weak var manager: DownloadManager?

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let id = downloadTask.taskIdentifier
        let fraction = totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0
        let name = downloadTask.response?.suggestedFilename
        Task { @MainActor [manager = self.manager] in manager?.progress(id, fraction, name: name) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let id = downloadTask.taskIdentifier
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            Task { @MainActor [manager = self.manager] in manager?.failed(id, message: "The server said \(http.statusCode).") }
            return
        }
        let name = downloadTask.response?.suggestedFilename
            ?? downloadTask.originalRequest?.url?.lastPathComponent
            ?? "Download"
        let target = ExtractionStore.uniqueURL(for: PathSanitizer.folderName(from: name), in: DownloadManager.folderNonisolated)
        do {
            try FileManager.default.moveItem(at: location, to: target)
            Task { @MainActor [manager = self.manager] in manager?.finished(id, file: target) }
        } catch {
            Task { @MainActor [manager = self.manager] in manager?.failed(id, message: error.localizedDescription) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, (error as NSError).code != NSURLErrorCancelled else { return }
        let id = task.taskIdentifier
        let message = error.localizedDescription
        Task { @MainActor [manager = self.manager] in manager?.failed(id, message: message) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor [manager = self.manager] in manager?.allEventsDelivered() }
    }
}

extension DownloadManager {
    /// Same as `folder`, usable from the download callbacks.
    nonisolated static var folderNonisolated: URL {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

/// Lets iOS wake the app to finish background downloads.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        MainActor.assumeIsolated {
            DownloadManager.shared.backgroundCompletion = completionHandler
        }
    }
}
