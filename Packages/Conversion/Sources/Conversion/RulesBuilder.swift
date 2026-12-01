import Core
import FilterEngine
import Foundation

/// Builds everything Safari needs from the stored filter lists and settings:
/// one rule file per blocker and the advanced-rules engine for the web extension.
public struct RulesBuilder: Sendable {
    public var container: SharedContainer
    public var store: FilterStore
    /// Text of our own list (`filters/your-adblocker.txt`), loaded with the ad filters.
    public var ownListText: String?
    public var planner: BlockerPlanner

    public init(container: SharedContainer, store: FilterStore, ownListText: String?, planner: BlockerPlanner = BlockerPlanner(converter: SafariRuleConverter())) {
        self.container = container
        self.store = store
        self.ownListText = ownListText
        self.planner = planner
    }

    /// Converts and writes all files. Does not ask Safari to reload.
    /// - Parameter settings: pass `SharedContainer.effectiveSettings()` so that
    ///   nothing is built while the user is not entitled.
    @discardableResult
    public func build(settings: UserSettings, preferredLanguages: [String], now: Date = Date()) throws -> ProtectionStatus {
        var lists: [(blocker: BlockerKind, lines: [String])] = []
        var missing: [Int] = []
        for filter in settings.enabledFilters(preferredLanguages: preferredLanguages) {
            guard let text = store.text(for: filter.id) else {
                missing.append(filter.id)
                continue
            }
            lists.append((filter.blocker, Self.lines(of: text)))
        }
        if settings.protectionEnabled, settings.enabledCategories.contains(.ads), let ownListText {
            lists.append((.custom, Self.lines(of: ownListText)))
        }
        if settings.protectionEnabled, !settings.testRules.isEmpty {
            lists.append((.custom, settings.testRules))
        }

        // Allowed sites are not converted here: they are appended to the finished
        // files by `BlockerRules.composeAll`, which the web extension can repeat
        // on its own when the user allows a site from the popup.
        let plan = planner.plan(groups: AffinityGrouping.group(lists))

        var blockers: [BlockerKind: ProtectionStatus.Blocker] = [:]
        for kind in BlockerKind.allCases {
            guard let slot = plan.slots[kind] else { continue }
            // Safari rejects an empty array; an empty blocker serves the inert rule.
            let json = slot.output.safariRuleCount == 0 ? BlockerRules.inertJSON : slot.output.json
            try BlockerRules.writeBase(json, for: kind, in: container)
            blockers[kind] = ProtectionStatus.Blocker(
                ruleCount: slot.output.safariRuleCount,
                jsonBytes: json.utf8.count,
                discardedRuleCount: slot.output.discardedRuleCount,
                groups: slot.groups
            )
        }

        try BlockerRules.composeAll(settings: settings, in: container)

        let advanced = plan.advancedRules
        try AdvancedRulesEngine.build(rules: advanced, in: container)

        container.rulesAreActive = settings.protectionEnabled
        let status = ProtectionStatus(builtAt: now, blockers: blockers, advancedRuleCount: advanced.count, missingFilterIDs: missing)
        try container.save(status)
        return status
    }

    static func lines(of text: String) -> [String] {
        // Lists use CRLF; split on any newline.
        text.split(whereSeparator: \.isNewline).map(String.init)
    }
}

/// The engine the Safari Web Extension queries for scriptlets, extended CSS and
/// other rules Safari cannot apply natively.
public enum AdvancedRulesEngine {
    /// The app and the web extension must use the same folder.
    public static func directory(in container: SharedContainer) -> URL {
        container.rootURL.appendingPathComponent("webext", isDirectory: true)
    }

    public static func build(rules: [String], in container: SharedContainer) throws {
        let url = directory(in: container)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let webExtension = try WebExtension(containerURL: url)
        _ = try webExtension.buildFilterEngine(rules: rules.joined(separator: "\n"))
    }
}
