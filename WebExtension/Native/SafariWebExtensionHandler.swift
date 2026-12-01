import Conversion
import Core
import Foundation
import SafariServices
import os

/// Native side of the Safari Web Extension. The background page sends it
/// messages (`browser.runtime.sendNativeMessage`); the answers come from
/// `WebExtensionMessageProcessor`, which reads the shared container.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    private static let log = Logger(subsystem: "YourAdblocker", category: "WebExtension")

    /// One processor per extension process, so the rules engine stays loaded.
    private static let processor: WebExtensionMessageProcessor? = {
        guard let container = SharedContainer.appGroup() else { return nil }
        let info = Bundle.main.infoDictionary
        return WebExtensionMessageProcessor(
            container: container,
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "",
            reportEmail: info?["ReportEmail"] as? String ?? ""
        )
    }()

    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        guard let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any],
              let processor = Self.processor
        else {
            Self.log.error("no message or no shared container")
            Self.complete(context, with: ["error": "unavailable"])
            return
        }

        let (reply, reload) = processor.handle(message)
        guard !reload.isEmpty else {
            Self.complete(context, with: reply)
            return
        }
        // The allowed sites changed: ask Safari to load the recomposed files.
        // The context and the reply are only touched again from this one task.
        nonisolated(unsafe) let pendingContext = context
        nonisolated(unsafe) let pendingReply = reply
        Task {
            var finalReply = pendingReply
            finalReply["reloaded"] = await Self.reload(reload)
            Self.complete(pendingContext, with: finalReply)
        }
    }

    private static func complete(_ context: NSExtensionContext, with reply: [String: Any]) {
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: reply]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }

    /// Reloads the blockers one by one. Returns false when Safari refused or did
    /// not answer; the app reloads them the next time it is opened.
    private static func reload(_ kinds: [BlockerKind]) async -> Bool {
        // This extension is `<app id>.WebExtension`; the blockers are `<app id>.Blocker…`.
        let appID = (Bundle.main.bundleIdentifier ?? "").split(separator: ".").dropLast().joined(separator: ".")
        for kind in kinds {
            let identifier = kind.extensionBundleID(appBundleID: appID)
            let error: Error? = await withCheckedContinuation { continuation in
                SFContentBlockerManager.reloadContentBlocker(withIdentifier: identifier) { error in
                    continuation.resume(returning: error)
                }
            }
            if let error {
                log.error("reload of \(identifier, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        return true
    }
}
