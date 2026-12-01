import Core
import Foundation
import os

/// Hands Safari the rule file for this blocker. Shared by all six extensions;
/// the blocker is derived from the extension's bundle identifier.
final class ContentBlockerRequestHandler: NSObject, NSExtensionRequestHandling {
    private static let log = Logger(subsystem: "YourAdblocker", category: "ContentBlocker")

    func beginRequest(with context: NSExtensionContext) {
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        Self.log.info("request for \(bundleID, privacy: .public)")
        guard let kind = BlockerKind(extensionBundleID: bundleID) else {
            Self.log.error("unknown blocker \(bundleID, privacy: .public)")
            context.completeRequest(returningItems: nil, completionHandler: nil)
            return
        }
        let container = SharedContainer.appGroup()
        // Without a running trial or a purchase the blocker serves no rules.
        let entitled = container?.isEntitled() ?? false
        guard let url = try? BlockerRules.fileToServe(for: kind, in: container, entitled: entitled),
              let attachment = NSItemProvider(contentsOf: url)
        else {
            Self.log.error("\(kind.rawValue, privacy: .public): no rule file (container available: \(container != nil))")
            context.completeRequest(returningItems: nil, completionHandler: nil)
            return
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? -1
        Self.log.info("\(kind.rawValue, privacy: .public): serving \(url.lastPathComponent, privacy: .public), \(size) bytes, container available: \(container != nil)")
        let item = NSExtensionItem()
        item.attachments = [attachment]
        context.completeRequest(returningItems: [item]) { expired in
            Self.log.info("\(kind.rawValue, privacy: .public): request completed, expired: \(expired)")
        }
    }
}
