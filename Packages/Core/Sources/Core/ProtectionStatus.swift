import Foundation

/// Result of the last build of the Safari rules, shown in the app.
public struct ProtectionStatus: Codable, Equatable, Sendable {
    public struct Blocker: Codable, Equatable, Sendable {
        public var ruleCount: Int
        public var jsonBytes: Int
        /// Rules left out because of Safari's limits.
        public var discardedRuleCount: Int
        /// Groups whose rules are in this blocker.
        public var groups: [BlockerKind]
        /// Error of the last reload, nil when Safari accepted the rules.
        public var reloadError: String?

        public init(ruleCount: Int, jsonBytes: Int, discardedRuleCount: Int, groups: [BlockerKind], reloadError: String? = nil) {
            self.ruleCount = ruleCount
            self.jsonBytes = jsonBytes
            self.discardedRuleCount = discardedRuleCount
            self.groups = groups
            self.reloadError = reloadError
        }
    }

    public var builtAt: Date
    public var blockers: [BlockerKind: Blocker]
    public var advancedRuleCount: Int
    /// Enabled lists for which no text was available.
    public var missingFilterIDs: [Int]
    /// How long conversion and Safari's reload took, for diagnostics.
    public var conversionSeconds: Double?
    public var reloadSeconds: Double?

    public init(builtAt: Date, blockers: [BlockerKind: Blocker], advancedRuleCount: Int, missingFilterIDs: [Int]) {
        self.builtAt = builtAt
        self.blockers = blockers
        self.advancedRuleCount = advancedRuleCount
        self.missingFilterIDs = missingFilterIDs
    }

    public var totalRuleCount: Int { blockers.values.reduce(0) { $0 + $1.ruleCount } }
    public var totalDiscardedRuleCount: Int { blockers.values.reduce(0) { $0 + $1.discardedRuleCount } }
}

extension SharedContainer {
    public var statusURL: URL { blockersDirectory.appendingPathComponent("status.json") }

    public func loadStatus() -> ProtectionStatus? {
        guard let data = try? Data(contentsOf: statusURL) else { return nil }
        return try? JSONDecoder().decode(ProtectionStatus.self, from: data)
    }

    public func save(_ status: ProtectionStatus) throws {
        try FileManager.default.createDirectory(at: blockersDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(status).write(to: statusURL, options: .atomic)
    }
}
