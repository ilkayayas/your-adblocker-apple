import Foundation
import OSLog
#if os(iOS)
import BackgroundTasks
#endif

/// Keeps the filter lists fresh while the app is not in use.
///
/// iOS: an app-refresh task. Each wake-up does one stage of the staged update
/// (download, convert, reload) because a wake-up is short. Known limit: after a
/// device restart iOS does not run the task until the app has been opened once.
/// macOS: a background activity that runs while the app is open.
enum BackgroundRefresh {
    static let interval: TimeInterval = 6 * 3600
    static let log = Logger(subsystem: "YourAdblocker", category: "BackgroundRefresh")

    /// Must be listed under `BGTaskSchedulerPermittedIdentifiers` in the Info.plist.
    static var taskIdentifier: String {
        (Bundle.main.bundleIdentifier ?? "") + ".refresh"
    }

    #if os(iOS)
    /// - Parameter soon: more stages are pending; ask for the next wake-up early.
    static func schedule(soon: Bool = false) {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: soon ? 60 : interval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // The simulator always refuses; on a device this means Background App
            // Refresh is switched off for the app or the device.
            log.error("could not schedule: \(error.localizedDescription, privacy: .public)")
        }
    }
    #else
    @MainActor private static var activity: NSBackgroundActivityScheduler?

    @MainActor
    static func start(engine: ProtectionEngine) {
        guard activity == nil else { return }
        let scheduler = NSBackgroundActivityScheduler(identifier: taskIdentifier)
        scheduler.repeats = true
        scheduler.interval = interval
        scheduler.qualityOfService = .utility
        scheduler.schedule { completion in
            Task { @MainActor in
                await engine.updateLists(force: false)
                completion(.finished)
            }
        }
        activity = scheduler
    }
    #endif
}
