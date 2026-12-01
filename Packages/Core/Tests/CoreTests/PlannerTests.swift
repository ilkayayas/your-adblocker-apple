import Foundation
import Testing
@testable import Core

/// Fake converter: one Safari rule per input rule, 100 bytes each; rules that do
/// not fit in the byte budget are discarded from the end.
private struct FakeConverter: RuleConverter {
    func convert(rules: [String], maxJSONBytes: Int) -> ConversionOutput {
        let capacity = maxJSONBytes / 100
        let kept = Array(rules.prefix(capacity))
        return ConversionOutput(
            json: kept.joined(separator: "\n"),
            safariRuleCount: kept.count,
            advancedRules: kept.filter { $0.contains("#%#") },
            discardedRuleCount: rules.count - kept.count
        )
    }
}

@Suite struct RuleSharderTests {
    @Test func recognizesRulesThatMustBeEverywhere() {
        #expect(RuleSharder.mustBeInEveryShard("@@||example.org^$document"))
        #expect(RuleSharder.mustBeInEveryShard("example.org#@#.ad"))
        #expect(RuleSharder.mustBeInEveryShard("example.org#@?#.ad:has(a)"))
        #expect(RuleSharder.mustBeInEveryShard("example.org#@%#//scriptlet('x')"))
        #expect(RuleSharder.mustBeInEveryShard("||ads.example^$badfilter"))
        #expect(!RuleSharder.mustBeInEveryShard("||ads.example^"))
        #expect(!RuleSharder.mustBeInEveryShard("example.org##.ad"))
        #expect(!RuleSharder.mustBeInEveryShard("||example.org/path#@anchor"))
    }

    @Test func splitsEvenlyAndCopiesExceptions() {
        let blocking = (0..<10).map { "||ads\($0).example^" }
        let exceptions = ["@@||good.example^", "site.example#@#.banner"]
        let shards = RuleSharder.split(blocking + exceptions, into: 2)
        #expect(shards.count == 2)
        for shard in shards {
            #expect(shard.filter { !RuleSharder.mustBeInEveryShard($0) }.count == 5)
            #expect(exceptions.allSatisfy(shard.contains))
        }
        let all = Set(shards.flatMap { $0 })
        #expect(all == Set(blocking + exceptions))
    }

    @Test func singleShardIsUnchanged() {
        #expect(RuleSharder.split(["a", "@@b"], into: 1) == [["a", "@@b"]])
    }
}

@Suite struct BlockerPlannerTests {
    private func rules(_ prefix: String, _ count: Int) -> [String] {
        (0..<count).map { "||\(prefix)\($0).example^" }
    }

    @Test func everythingFitsInItsOwnBlocker() {
        let planner = BlockerPlanner(budget: BlockerBudget(maxJSONBytes: 10_000), converter: FakeConverter())
        let plan = planner.plan(groups: [.general: rules("ads", 50), .privacy: rules("track", 80)])
        #expect(plan.splitGroups.isEmpty)
        #expect(plan.discardedRuleCount == 0)
        #expect(plan.slots[.general]?.output.safariRuleCount == 50)
        #expect(plan.slots[.privacy]?.output.safariRuleCount == 80)
        #expect(plan.slots[.other]?.output.safariRuleCount == 0)
        #expect(plan.slots[.general]?.groups == [.general])
        #expect(plan.slots[.other]?.groups == [])
        #expect(plan.slots.count == BlockerKind.allCases.count)
    }

    @Test func overflowingGroupsUseTheSpareBlockers() {
        // Capacity 100 rules per blocker; ads has 150, privacy 180.
        let planner = BlockerPlanner(budget: BlockerBudget(maxJSONBytes: 10_000), converter: FakeConverter())
        let ads = rules("ads", 148) + ["@@||ok.example^", "x.example#@#.ad"]
        let plan = planner.plan(groups: [.general: ads, .privacy: rules("track", 180), .other: ["||other.example^"]])
        #expect(plan.splitGroups == [.general, .privacy])
        #expect(plan.discardedRuleCount == 0)
        #expect(plan.slots[.other]?.groups == [.other, .general])
        #expect(plan.slots[.custom]?.groups == [.privacy])
        // Exceptions are present in both ads shards.
        for kind in [BlockerKind.general, .other] {
            let json = plan.slots[kind]!.output.json
            #expect(json.contains("@@||ok.example^"))
            #expect(json.contains("x.example#@#.ad"))
        }
        #expect(plan.slots[.other]!.output.json.contains("||other.example^"))
        // No blocking rule is lost.
        let general = Set(plan.slots[.general]!.output.json.split(separator: "\n").map(String.init))
        let other = Set(plan.slots[.other]!.output.json.split(separator: "\n").map(String.init))
        #expect(general.union(other).isSuperset(of: Set(ads)))
    }

    @Test func reportsWhatStillDoesNotFit() {
        // Three overflowing groups but only two spare blockers.
        let planner = BlockerPlanner(budget: BlockerBudget(maxJSONBytes: 10_000), converter: FakeConverter())
        let plan = planner.plan(groups: [
            .general: rules("a", 150), .privacy: rules("p", 150), .security: rules("s", 150),
        ])
        #expect(plan.splitGroups == [.general, .privacy])
        #expect(plan.slots[.security]?.output.discardedRuleCount == 50)
        #expect(plan.discardedRuleCount == 50)
    }

    @Test func allowlistGoesIntoEveryBlocker() {
        let planner = BlockerPlanner(budget: BlockerBudget(maxJSONBytes: 10_000), converter: FakeConverter())
        let plan = planner.plan(groups: [.general: rules("ads", 3)], allowlistRules: ["@@||example.org^$document"])
        for kind in BlockerKind.allCases {
            #expect(plan.slots[kind]!.output.json.contains("@@||example.org^$document"))
        }
    }

    @Test func advancedRulesAreMergedWithoutDuplicates() {
        let planner = BlockerPlanner(budget: BlockerBudget(maxJSONBytes: 10_000), converter: FakeConverter())
        let scriptlet = "example.org#%#//scriptlet('abort-on-property-read', 'x')"
        let plan = planner.plan(groups: [.general: [scriptlet, "||a.example^"], .privacy: [scriptlet]])
        #expect(plan.advancedRules == [scriptlet])
    }

    @Test func duplicateRulesAreRemoved() {
        let planner = BlockerPlanner(budget: BlockerBudget(maxJSONBytes: 10_000), converter: FakeConverter())
        let plan = planner.plan(groups: [.general: ["||a.example^", "||a.example^", "||b.example^"]])
        #expect(plan.slots[.general]?.output.safariRuleCount == 2)
    }
}
