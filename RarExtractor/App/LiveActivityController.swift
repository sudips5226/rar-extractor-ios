import ActivityKit
import Foundation
import WidgetKit

/// Shows extraction progress on the Lock Screen and in the Dynamic Island.
@MainActor
final class LiveActivityController {
    static let shared = LiveActivityController()

    private var activity: Activity<ExtractionActivityAttributes>?
    private var lastUpdate = Date.distantPast
    private var lastProgress = -1.0

    func start(title: String) {
        end(success: false, immediately: true)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = ExtractionActivityAttributes.ContentState(progress: 0, detail: "Starting…", finished: false)
        activity = try? Activity.request(
            attributes: ExtractionActivityAttributes(title: title),
            content: ActivityContent(state: state, staleDate: nil),
            pushType: nil
        )
        lastUpdate = .distantPast
        lastProgress = -1
    }

    /// Throttled: iOS limits how often Live Activities may update.
    func update(progress: Double, detail: String) {
        guard let activity else { return }
        let now = Date()
        guard now.timeIntervalSince(lastUpdate) >= 1 || progress - lastProgress >= 0.05 else { return }
        lastUpdate = now
        lastProgress = progress
        let state = ExtractionActivityAttributes.ContentState(progress: progress, detail: detail, finished: false)
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }

    func end(success: Bool, immediately: Bool = false) {
        guard let activity else { return }
        self.activity = nil
        let state = ExtractionActivityAttributes.ContentState(
            progress: success ? 1 : lastProgress.clamped(to: 0...1),
            detail: success ? "Done" : "Stopped",
            finished: true
        )
        Task {
            await activity.end(ActivityContent(state: state, staleDate: nil),
                               dismissalPolicy: immediately ? .immediate : .after(.now + 30))
        }
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

/// Records finished extractions for the home-screen widget.
enum RecentActivity {
    static func record(name: String, folder: URL) {
        let count = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey])?
            .allObjects as? [URL] ?? []).filter { !$0.isDirectory }.count
        RecentStore.record(RecentExtraction(name: name, folderName: folder.lastPathComponent, fileCount: count, date: Date()))
        WidgetCenter.shared.reloadAllTimelines()
    }
}
