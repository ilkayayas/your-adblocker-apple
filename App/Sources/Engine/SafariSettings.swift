import Core
import Foundation
import SafariServices

/// Opens the place where the user turns our Safari extensions on.
enum SafariSettings {
    /// Whether the system can take the user straight to the extension settings.
    static var canOpenDirectly: Bool {
        #if os(iOS)
        if #available(iOS 26.2, *) { return true }
        return false
        #else
        return true
        #endif
    }

    /// With one blocker, Settings opens that extension's page; with several it
    /// opens the list of Safari extensions. Returns false when the system offers
    /// no direct way (iOS before 26.2) or the call failed.
    @MainActor @discardableResult
    static func open(for kinds: [BlockerKind]) async -> Bool {
        let appID = Bundle.main.bundleIdentifier ?? ""
        let identifiers = kinds.map { $0.extensionBundleID(appBundleID: appID) }
        #if os(iOS)
        guard #available(iOS 26.2, *) else { return false }
        return await withCheckedContinuation { continuation in
            SFSafariSettings.openExtensionsSettings(forIdentifiers: identifiers) { error in
                if let error { print("openExtensionsSettings failed: \(error)") }
                continuation.resume(returning: error == nil)
            }
        }
        #else
        guard let first = identifiers.first else { return false }
        return await withCheckedContinuation { continuation in
            SFSafariApplication.showPreferencesForExtension(withIdentifier: first) { error in
                continuation.resume(returning: error == nil)
            }
        }
        #endif
    }
}
