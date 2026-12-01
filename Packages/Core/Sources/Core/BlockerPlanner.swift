import Foundation

/// Limits Safari puts on one content blocker.
public struct BlockerBudget: Equatable, Sendable {
    /// Upper bound for the rule JSON of one blocker, in bytes.
    public var maxJSONBytes: Int

    public init(maxJSONBytes: Int) {
        self.maxJSONBytes = maxJSONBytes
    }

    /// The cap AdGuard for iOS applies from iOS 17.2 (Apple FB13282146): about
    /// 19 MB. The stricter 10 MB cap of iOS 17.0–17.1 is why the app requires 17.2.
    public static let current = BlockerBudget(maxJSONBytes: 19_000_000)
}

/// What a rule converter produced for one blocker.
public struct ConversionOutput: Equatable, Sendable {
    public var json: String
    public var safariRuleCount: Int
    public var advancedRules: [String]
    /// Rules the converter had to drop to stay within the limits.
    public var discardedRuleCount: Int
    public var errorCount: Int

    public init(json: String, safariRuleCount: Int, advancedRules: [String] = [], discardedRuleCount: Int = 0, errorCount: Int = 0) {
        self.json = json
        self.safariRuleCount = safariRuleCount
        self.advancedRules = advancedRules
        self.discardedRuleCount = discardedRuleCount
        self.errorCount = errorCount
    }
}

/// Turns filter rules into Safari rule JSON. The app implements this with
/// SafariConverterLib; tests use a fake.
public protocol RuleConverter: Sendable {
    func convert(rules: [String], maxJSONBytes: Int) -> ConversionOutput
}

/// Splits one group of rules into shards for several blockers.
public enum RuleSharder {
    /// Rules that must be present in every shard: an exception only works inside
    /// its own blocker, and `$badfilter` must sit next to the rule it disables.
    public static func mustBeInEveryShard(_ rule: String) -> Bool {
        if rule.hasPrefix("@@") { return true }
        if rule.contains("badfilter") { return true }
        // Cosmetic exceptions: #@#, #@?#, #@$#, #@%#
        if let range = rule.range(of: "#@"), let next = rule[range.upperBound...].first {
            return next == "#" || next == "?" || next == "$" || next == "%"
        }
        return false
    }

    /// Deals the rules round-robin so that every shard gets a similar mix, and
    /// copies the exception rules into each shard.
    public static func split(_ rules: [String], into count: Int) -> [[String]] {
        guard count > 1 else { return [rules] }
        var shards = Array(repeating: [String](), count: count)
        var shared: [String] = []
        var index = 0
        for rule in rules {
            if mustBeInEveryShard(rule) {
                shared.append(rule)
            } else {
                shards[index % count].append(rule)
                index += 1
            }
        }
        return shards.map { $0 + shared }
    }
}

/// Decides which rules go into which of the six blockers and converts them.
public struct BlockerPlanner: Sendable {
    /// Result for one blocker.
    public struct Slot: Equatable, Sendable {
        public var output: ConversionOutput
        /// Groups whose rules ended up in this blocker (its own plus any overflow).
        public var groups: [BlockerKind]
    }

    public struct Plan: Equatable, Sendable {
        public var slots: [BlockerKind: Slot]
        /// Groups that were split over two blockers.
        public var splitGroups: [BlockerKind]

        /// Advanced rules of all blockers, without duplicates, in a stable order.
        public var advancedRules: [String] {
            var seen = Set<String>()
            var result: [String] = []
            for kind in BlockerKind.allCases {
                for rule in slots[kind]?.output.advancedRules ?? [] where seen.insert(rule).inserted {
                    result.append(rule)
                }
            }
            return result
        }

        public var discardedRuleCount: Int {
            slots.values.reduce(0) { $0 + $1.output.discardedRuleCount }
        }
    }

    /// Groups in the order in which they get a spare blocker when they overflow.
    public static let overflowPriority: [BlockerKind] = [.general, .privacy, .security, .annoyances]
    /// Blockers that normally carry almost nothing and can take a second shard.
    public static let spareSlots: [BlockerKind] = [.other, .custom]

    public var budget: BlockerBudget
    public var converter: any RuleConverter

    public init(budget: BlockerBudget = .current, converter: any RuleConverter) {
        self.budget = budget
        self.converter = converter
    }

    /// - Parameters:
    ///   - groups: rules per blocker after affinity grouping.
    ///   - allowlistRules: exception rules for the user's allowed sites; added to every blocker.
    public func plan(groups: [BlockerKind: [String]], allowlistRules: [String] = []) -> Plan {
        var contents: [BlockerKind: [String]] = [:]
        var members: [BlockerKind: [BlockerKind]] = [:]
        var outputs: [BlockerKind: ConversionOutput] = [:]
        for kind in BlockerKind.allCases {
            contents[kind] = Self.unique(groups[kind] ?? [])
            members[kind] = contents[kind]!.isEmpty ? [] : [kind]
        }

        func convert(_ kind: BlockerKind) -> ConversionOutput {
            converter.convert(rules: Self.unique(contents[kind]! + allowlistRules), maxJSONBytes: budget.maxJSONBytes)
        }

        // First pass: every group in its own blocker.
        for kind in BlockerKind.allCases {
            outputs[kind] = convert(kind)
        }

        // Second pass: a group that does not fit shares a spare blocker.
        var spare = Self.spareSlots
        var splitGroups: [BlockerKind] = []
        for kind in Self.overflowPriority where outputs[kind]!.discardedRuleCount > 0 {
            guard let target = spare.first else { break }
            spare.removeFirst()
            let shards = RuleSharder.split(contents[kind]!, into: 2)
            contents[kind] = shards[0]
            contents[target] = Self.unique(contents[target]! + shards[1])
            members[target]!.append(kind)
            splitGroups.append(kind)
            outputs[kind] = convert(kind)
            outputs[target] = convert(target)
        }

        var slots: [BlockerKind: Slot] = [:]
        for kind in BlockerKind.allCases {
            slots[kind] = Slot(output: outputs[kind]!, groups: members[kind]!)
        }
        return Plan(slots: slots, splitGroups: splitGroups)
    }

    private static func unique(_ rules: [String]) -> [String] {
        var seen = Set<String>()
        return rules.filter { seen.insert($0).inserted }
    }
}
