import UIKit
import BackgroundTasks

/// Keeps a long extraction going when the user switches to another app.
///
/// - On every iOS version we ask for the usual short background grace period.
/// - On iOS 26+ we also start a "continued processing" task, which lets the work
///   run to completion in the background and shows its progress in a system banner.
@MainActor
final class BackgroundActivity {
    static let shared = BackgroundActivity()

    private var legacyTask: UIBackgroundTaskIdentifier = .invalid
    private var onExpire: (() -> Void)?
    private var title = ""
    private var lastProgress: Double = 0
    private var continuedTask: AnyObject?   // BGContinuedProcessingTask (iOS 26+)

    nonisolated static var continuedTaskIdentifier: String {
        (Bundle.main.bundleIdentifier ?? "RarExtractor") + ".extract"
    }

    /// iOS crashes if we register an identifier that isn't listed in Info.plist.
    /// That can happen when a sideloading tool changes the app's bundle ID, so check first.
    nonisolated static var canUseContinuedTask: Bool {
        let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        return permitted.contains(continuedTaskIdentifier)
    }

    /// Call once, at app launch.
    nonisolated static func registerHandlers() {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), canUseContinuedTask {
            _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: continuedTaskIdentifier, using: .main) { task in
                guard let task = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                MainActor.assumeIsolated {
                    BackgroundActivity.shared.attach(task)
                }
            }
        }
        #endif
    }

    /// Call when extraction starts. `onExpire` cancels the work if iOS (or the
    /// user, from the system banner) stops it.
    func begin(title: String, onExpire: @escaping () -> Void) {
        end(success: false)
        self.title = title
        self.onExpire = onExpire
        lastProgress = 0

        LiveActivityController.shared.start(title: title)

        legacyTask = UIApplication.shared.beginBackgroundTask(withName: "Extract") { [weak self] in
            // Time's up for the short grace period. The app is just suspended
            // (extraction resumes when it comes back) unless the iOS 26 task keeps it alive.
            MainActor.assumeIsolated { self?.endLegacyTask() }
        }

        #if compiler(>=6.2)
        if #available(iOS 26.0, *), Self.canUseContinuedTask {
            let request = BGContinuedProcessingTaskRequest(
                identifier: Self.continuedTaskIdentifier,
                title: title,
                subtitle: "Starting…"
            )
            request.strategy = .fail
            do {
                try BGTaskScheduler.shared.submit(request)
            } catch {
                // Not available (e.g. too many tasks): the short grace period still applies.
            }
        }
        #endif
    }

    func update(progress: Double, file: String) {
        lastProgress = progress
        LiveActivityController.shared.update(progress: progress, detail: (file as NSString).lastPathComponent)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let task = continuedTask as? BGContinuedProcessingTask {
            task.progress.completedUnitCount = Int64(progress * 1000)
            if !file.isEmpty {
                task.updateTitle(title, subtitle: (file as NSString).lastPathComponent)
            }
        }
        #endif
    }

    func end(success: Bool) {
        LiveActivityController.shared.end(success: success)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let task = continuedTask as? BGContinuedProcessingTask {
            task.progress.completedUnitCount = task.progress.totalUnitCount
            task.setTaskCompleted(success: success)
        }
        #endif
        continuedTask = nil
        onExpire = nil
        endLegacyTask()
    }

    private func endLegacyTask() {
        if legacyTask != .invalid {
            UIApplication.shared.endBackgroundTask(legacyTask)
            legacyTask = .invalid
        }
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private func attach(_ task: BGContinuedProcessingTask) {
        guard onExpire != nil else {
            // Extraction already finished before iOS started the task.
            task.setTaskCompleted(success: true)
            return
        }
        continuedTask = task
        task.progress.totalUnitCount = 1000
        task.progress.completedUnitCount = Int64(lastProgress * 1000)
        task.expirationHandler = {
            DispatchQueue.main.async {
                BackgroundActivity.shared.onExpire?()
            }
        }
    }
    #endif
}
