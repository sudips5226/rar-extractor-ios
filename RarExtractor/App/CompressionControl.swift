import Foundation
import UIKit

/// Stop and pause switch for one compression job, shared with the worker thread.
///
/// The compressors call `checkpoint()` between chunks: it waits there while
/// the job is paused, and returns true once the job is cancelled.
///
/// With "Keep compressing in the background" turned off, the job pauses
/// itself when the app goes to the background and picks up again when the
/// user comes back.
final class CompressionControl: @unchecked Sendable {
    private let condition = NSCondition()
    private var cancelled = false
    private var paused = false
    private var everPaused = false
    private var observers: [NSObjectProtocol] = []

    init(pauseInBackground: Bool) {
        guard pauseInBackground else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                            object: nil, queue: .main) { [weak self] _ in self?.pause() })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                            object: nil, queue: .main) { [weak self] _ in self?.resume() })
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    var isCancelled: Bool {
        condition.lock(); defer { condition.unlock() }
        return cancelled
    }

    func cancel() {
        condition.lock()
        cancelled = true
        condition.broadcast()
        condition.unlock()
    }

    func pause() {
        condition.lock(); paused = true; everPaused = true; condition.unlock()
    }

    /// True if the job was paused at some point (its timing isn't a fair speed sample).
    var wasPaused: Bool {
        condition.lock(); defer { condition.unlock() }
        return everPaused
    }

    func resume() {
        condition.lock()
        paused = false
        condition.broadcast()
        condition.unlock()
    }

    /// Waits while paused. Returns true if the job should stop.
    func checkpoint() -> Bool {
        condition.lock(); defer { condition.unlock() }
        while paused && !cancelled { condition.wait() }
        return cancelled
    }

    /// Stops listening for app switches once the job is over.
    func finish() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        resume()
    }
}

/// Passes progress on only when it has moved by at least half a percent,
/// so a big job doesn't flood the main thread with updates.
final class ProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var last = -1.0

    func shouldSend(_ value: Double) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard value >= 1 || value - last >= 0.005 else { return false }
        last = value
        return true
    }
}
