import Core
import Foundation
import Observation
import SafariServices

/// Which of our content blockers the user has turned on in Safari.
@MainActor
@Observable
final class SafariState {
    private(set) var enabled: [BlockerKind: Bool] = [:]
    private(set) var hasLoaded = false
    /// Whether the web extension is on. Nil when the system cannot tell
    /// (iOS before 26.2).
    private(set) var webExtensionEnabled: Bool?

    var enabledCount: Int { enabled.values.filter { $0 }.count }
    var allEnabled: Bool { hasLoaded && enabledCount == BlockerKind.allCases.count }

    /// Safari's state queries are made one at a time: concurrent first calls can race.
    func refresh() async {
        #if DEBUG
        // App Store screenshots show the app as it looks after setup, also on
        // simulators where the switches cannot be set automatically.
        if ProcessInfo.processInfo.arguments.contains("-screenshotMode") {
            for kind in BlockerKind.allCases { enabled[kind] = true }
            webExtensionEnabled = true
            hasLoaded = true
            return
        }
        #endif
        let appID = Bundle.main.bundleIdentifier ?? ""
        for kind in BlockerKind.allCases {
            let state = try? await SFContentBlockerManager.stateOfContentBlocker(
                withIdentifier: kind.extensionBundleID(appBundleID: appID))
            enabled[kind] = state?.isEnabled ?? false
        }
        webExtensionEnabled = await Self.webExtensionState(identifier: appID + ".WebExtension")
        hasLoaded = true
    }

    private static func webExtensionState(identifier: String) async -> Bool? {
        #if os(macOS)
        return try? await SFSafariExtensionManager.stateOfSafariExtension(withIdentifier: identifier).isEnabled
        #else
        guard #available(iOS 26.2, *) else { return nil }
        return try? await SFSafariExtensionManager.stateOfExtension(withIdentifier: identifier).isEnabled
        #endif
    }
}
