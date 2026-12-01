import Foundation

/// Locations inside the App Group container shared by the app and its extensions.
public struct SharedContainer: Sendable {
    /// Info.plist key every target uses to carry the App Group identifier.
    public static let appGroupInfoKey = "AppGroupIdentifier"

    public let rootURL: URL

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    /// The container of the App Group named in the main bundle's Info.plist.
    /// Returns nil when the key is missing or the group is not provisioned.
    public static func appGroup(bundle: Bundle = .main) -> SharedContainer? {
        guard let groupID = bundle.object(forInfoDictionaryKey: appGroupInfoKey) as? String,
              !groupID.isEmpty,
              let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        else { return nil }
        return SharedContainer(rootURL: url)
    }

    /// Directory with one Safari rule JSON file per blocker.
    public var blockersDirectory: URL {
        rootURL.appendingPathComponent("blockers", isDirectory: true)
    }

    public func rulesURL(for kind: BlockerKind) -> URL {
        blockersDirectory.appendingPathComponent(kind.rulesFileName)
    }
}
