import Foundation
import Testing
@testable import Conversion
import Core

/// End-to-end build with the real bundled snapshot. Skipped when the snapshot
/// has not been fetched (scripts/update-snapshot.sh).
@Suite struct RulesBuilderTests {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private static let snapshot = repoRoot.appendingPathComponent("Snapshot/ios", isDirectory: true)
    private static var snapshotAvailable: Bool {
        FileManager.default.fileExists(atPath: snapshot.appendingPathComponent("2.txt").path)
    }

    private func makeBuilder() throws -> RulesBuilder {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let container = SharedContainer(rootURL: root)
        let ownList = try String(contentsOf: Self.repoRoot.appendingPathComponent("filters/your-adblocker.txt"), encoding: .utf8)
        return RulesBuilder(
            container: container,
            store: FilterStore(container: container, snapshotDirectory: Self.snapshot),
            ownListText: ownList
        )
    }

    private func rules(_ kind: BlockerKind, _ builder: RulesBuilder) throws -> [[String: Any]] {
        let data = try Data(contentsOf: builder.container.rulesURL(for: kind))
        return try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    }

    @Test(.enabled(if: snapshotAvailable)) func defaultTurkishSetFitsWithoutLosses() throws {
        let builder = try makeBuilder()
        let status = try builder.build(settings: UserSettings(), preferredLanguages: ["tr-TR"])

        #expect(status.missingFilterIDs.isEmpty)
        #expect(status.totalDiscardedRuleCount == 0)
        #expect(status.blockers[.general]!.ruleCount > 30_000)
        #expect(status.blockers[.privacy]!.ruleCount > 100_000)
        #expect(status.blockers[.security]!.ruleCount > 500)
        #expect(status.advancedRuleCount > 5_000)
        for (kind, blocker) in status.blockers {
            #expect(blocker.ruleCount <= 150_000, "\(kind)")
            #expect(blocker.jsonBytes <= BlockerBudget.current.maxJSONBytes, "\(kind)")
            #expect(try rules(kind, builder).count >= 1)
        }
        // Our own list hides ad-server click links through the Custom blocker.
        let custom = try String(contentsOf: builder.container.rulesURL(for: .custom), encoding: .utf8)
        #expect(custom.contains("doubleclick.net/gampad/clk"))
        #expect(builder.container.loadStatus() == status)
        let engineFiles = try FileManager.default.subpathsOfDirectory(atPath: AdvancedRulesEngine.directory(in: builder.container).path)
        #expect(engineFiles.contains { $0.hasSuffix("engine.bin") })
    }

    @Test(.enabled(if: snapshotAvailable)) func allowlistedSiteIsExemptInEveryBlocker() throws {
        let builder = try makeBuilder()
        var settings = UserSettings()
        settings.allowlist = ["allowed-site.example"]
        try builder.build(settings: settings, preferredLanguages: ["en"])
        for kind in BlockerKind.allCases {
            let text = try String(contentsOf: builder.container.rulesURL(for: kind), encoding: .utf8)
            #expect(text.contains("allowed-site"), "\(kind)")
        }
    }

    @Test func protectionOffLeavesOnlyInertRules() throws {
        let builder = try makeBuilder()
        var settings = UserSettings()
        settings.protectionEnabled = false
        settings.allowlist = ["example.org"]
        let status = try builder.build(settings: settings, preferredLanguages: ["tr"])
        #expect(status.totalRuleCount == 0)
        #expect(status.advancedRuleCount == 0)
        for kind in BlockerKind.allCases {
            let text = try String(contentsOf: builder.container.rulesURL(for: kind), encoding: .utf8)
            #expect(text == BlockerRules.inertJSON)
        }
    }
}
