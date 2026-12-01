import ContentBlockerConverter
import Conversion
import Core
import Foundation

// Usage: plan-check <maxJSONBytes> <safariVersion> <blocker>=<file> ...
// Example: plan-check 10000000 16.4 general=2.txt general=13.txt privacy=3.txt
let arguments = CommandLine.arguments.dropFirst()
guard arguments.count >= 3, let maxBytes = Int(arguments.first!), let version = Double(arguments.dropFirst().first!) else {
    print("usage: plan-check <maxJSONBytes> <safariVersion> <blocker>=<file> ...")
    exit(2)
}

var lists: [(blocker: BlockerKind, lines: [String])] = []
for argument in arguments.dropFirst(2) {
    let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
    guard parts.count == 2, let kind = BlockerKind(rawValue: parts[0]),
          let text = try? String(contentsOfFile: parts[1], encoding: .utf8) else {
        print("cannot read \(argument)")
        exit(2)
    }
    lists.append((kind, text.components(separatedBy: .newlines)))
}

let clock = ContinuousClock()
let start = clock.now
let groups = AffinityGrouping.group(lists)
let planner = BlockerPlanner(
    budget: BlockerBudget(maxJSONBytes: maxBytes),
    converter: SafariRuleConverter(safariVersion: SafariVersion(version))
)
let plan = planner.plan(groups: groups)
let elapsed = clock.now - start

print("budget \(maxBytes) bytes, Safari \(version), split groups: \(plan.splitGroups.map(\.rawValue))")
for kind in BlockerKind.allCases {
    let slot = plan.slots[kind]!
    let megabytes = String(format: "%5.1f", Double(slot.output.json.utf8.count) / 1_000_000)
    print("\(kind.rawValue.padding(toLength: 11, withPad: " ", startingAt: 0)) rules \(String(slot.output.safariRuleCount).padding(toLength: 7, withPad: " ", startingAt: 0)) json \(megabytes) MB  discarded \(slot.output.discardedRuleCount)  holds \(slot.groups.map(\.rawValue))")
}
print("advanced rules: \(plan.advancedRules.count), discarded in total: \(plan.discardedRuleCount), time: \(elapsed)")
