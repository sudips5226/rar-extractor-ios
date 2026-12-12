import Foundation
import Observation

/// Extracts many archives one after another.
@MainActor
@Observable
final class BatchViewModel {
    struct Job: Identifiable {
        enum Status: Equatable {
            case waiting
            case extracting(Double)
            case done(String)
            case needsPassword
            case failed(String)
        }

        let id = UUID()
        let name: String
        let urls: [URL]
        var status: Status = .waiting
    }

    var jobs: [Job] = []
    /// Tried on every password-protected archive.
    var password = ""
    /// nil = the app's own folder.
    var destination: URL?
    var isRunning = false

    @ObservationIgnored private var cancelFlag = CancelFlag()

    var finishedCount: Int {
        jobs.filter { if case .done = $0.status { return true }; return false }.count
    }

    var hasWaitingJobs: Bool {
        jobs.contains { $0.status == .waiting || $0.status == .needsPassword }
    }

    /// Adds files, grouping the parts of multi-part RARs into one job.
    func add(_ urls: [URL]) {
        var groups: [String: [URL]] = [:]
        var order: [String] = []
        for url in urls {
            let name = url.lastPathComponent
            let isRarPart = name.range(of: #"(?i)(\.part\d+\.rar|\.r\d{2,3}|\.rar)$"#, options: .regularExpression) != nil
            let key = isRarPart ? "rar:" + ArchiveFormat.baseName(of: name).lowercased() : "file:" + url.path
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(url)
        }
        for key in order {
            guard let members = groups[key], let first = members.first else { continue }
            jobs.append(Job(name: ArchiveFormat.baseName(of: first.lastPathComponent), urls: members))
        }
    }

    func remove(at offsets: IndexSet) {
        guard !isRunning else { return }
        jobs.remove(atOffsets: offsets)
    }

    func clearFinished() {
        jobs.removeAll { if case .done = $0.status { return true }; return false }
    }

    func cancel() {
        cancelFlag.cancel()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        let flag = CancelFlag()
        cancelFlag = flag
        BackgroundActivity.shared.begin(title: "Extracting \(jobs.count) archives") { [weak self] in
            self?.cancel()
        }

        Task {
            let parent = destination
            let scoped = parent?.startAccessingSecurityScopedResource() ?? false
            defer { if scoped { parent?.stopAccessingSecurityScopedResource() } }

            for index in jobs.indices {
                guard !flag.isCancelled else { break }
                guard jobs[index].status == .waiting || jobs[index].status == .needsPassword else { continue }
                await run(index, parent: parent, flag: flag)
                BackgroundActivity.shared.update(progress: Double(index + 1) / Double(max(jobs.count, 1)),
                                                 file: jobs[index].name)
            }
            BackgroundActivity.shared.end(success: !flag.isCancelled)
            isRunning = false
        }
    }

    private func run(_ index: Int, parent: URL?, flag: CancelFlag) async {
        let urls = jobs[index].urls
        let pwd = password.isEmpty ? nil : password
        jobs[index].status = .extracting(0)
        let model = self
        let jobID = jobs[index].id

        do {
            let source = try await Task.detached(priority: .userInitiated) {
                try ArchiveImporter.makeSource(from: urls)
            }.value
            defer { source.discard() }

            let summary = try await Task.detached(priority: .userInitiated) {
                try ArchiveEngine.open(source, password: pwd)
            }.value
            if summary.missingParts {
                jobs[index].status = .failed("Some parts are missing.")
                return
            }
            if summary.needsPassword && pwd == nil {
                jobs[index].status = .needsPassword
                return
            }

            let destination = ExtractionStore.newFolder(named: source.displayName, in: parent)
            do {
                try await Task.detached(priority: .userInitiated) {
                    try ArchiveEngine.extract(
                        source, password: pwd, ids: nil, summary: summary, to: destination,
                        progress: { value, _ in
                            Task { @MainActor in model.setProgress(value, for: jobID) }
                        },
                        isCancelled: { flag.isCancelled }
                    )
                }.value
                jobs[index].status = .done(destination.lastPathComponent)
            } catch {
                try? FileManager.default.removeItem(at: destination)
                throw error
            }
        } catch let error as ArchiveError where error == .passwordRequired || error == .wrongPassword {
            jobs[index].status = .needsPassword
        } catch ArchiveError.cancelled {
            jobs[index].status = .waiting
        } catch {
            jobs[index].status = .failed(error.localizedDescription)
        }
    }

    private func setProgress(_ value: Double, for id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              case .extracting = jobs[index].status else { return }
        jobs[index].status = .extracting(value)
    }
}
