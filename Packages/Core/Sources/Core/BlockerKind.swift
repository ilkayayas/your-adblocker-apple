import Foundation

/// The six Safari content blockers, one per AdGuard affinity group.
public enum BlockerKind: String, CaseIterable, Codable, Sendable {
    case general
    case privacy
    case security
    case annoyances
    case other
    case custom

    /// Last component of the extension's bundle identifier, e.g. `BlockerGeneral`.
    public var bundleIDSuffix: String {
        "Blocker" + rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }

    /// Bundle identifier of the content blocker extension for an app bundle identifier.
    public func extensionBundleID(appBundleID: String) -> String {
        "\(appBundleID).\(bundleIDSuffix)"
    }

    /// Finds the blocker from an extension's own bundle identifier.
    public init?(extensionBundleID: String) {
        guard let suffix = extensionBundleID.split(separator: ".").last,
              let kind = Self.allCases.first(where: { $0.bundleIDSuffix == suffix })
        else { return nil }
        self = kind
    }

    /// File name of the pre-built Safari rule JSON inside the shared container.
    public var rulesFileName: String { "\(rawValue).json" }
}
