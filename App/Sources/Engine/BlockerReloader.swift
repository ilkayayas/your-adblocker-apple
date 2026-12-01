import Core
import Foundation
import SafariServices

/// Asks Safari to load the rule files again.
enum BlockerReloader {
    struct TimedOut: LocalizedError {
        var errorDescription: String? { "Safari did not answer in time." }
    }

    /// Reloads the blockers one after the other and returns the error per blocker
    /// (nil when Safari accepted the rules). Safari's first calls must not run
    /// concurrently, and a failed reload is retried once because Safari sometimes
    /// fails on an internal race.
    static func reloadAll(appBundleID: String) async -> [BlockerKind: String?] {
        var errors: [BlockerKind: String?] = [:]
        for kind in BlockerKind.allCases {
            let identifier = kind.extensionBundleID(appBundleID: appBundleID)
            var failure: Error?
            for _ in 0..<2 {
                failure = await reload(identifier)
                if failure == nil { break }
            }
            errors[kind] = failure.map { $0.localizedDescription }
        }
        return errors
    }

    /// Safari occasionally never calls back, so the wait is limited to 30 seconds.
    private static func reload(_ identifier: String, timeout: Duration = .seconds(30)) async -> Error? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Error?, Never>) in
            let gate = ResumeOnce(continuation)
            SFContentBlockerManager.reloadContentBlocker(withIdentifier: identifier) { error in
                gate.resume(error)
            }
            Task {
                try? await Task.sleep(for: timeout)
                gate.resume(TimedOut())
            }
        }
    }

    private final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Error?, Never>?

        init(_ continuation: CheckedContinuation<Error?, Never>) {
            self.continuation = continuation
        }

        func resume(_ error: Error?) {
            let pending = lock.withLock { () -> CheckedContinuation<Error?, Never>? in
                defer { continuation = nil }
                return continuation
            }
            pending?.resume(returning: error)
        }
    }
}
