import Foundation
import Testing
@testable import Core

@Suite struct BlockerKindTests {
    @Test func bundleIDRoundTrip() {
        for kind in BlockerKind.allCases {
            let id = kind.extensionBundleID(appBundleID: "com.example.app")
            #expect(BlockerKind(extensionBundleID: id) == kind)
        }
        #expect(BlockerKind.general.extensionBundleID(appBundleID: "a.b") == "a.b.BlockerGeneral")
    }

    @Test func unknownBundleIDIsRejected() {
        #expect(BlockerKind(extensionBundleID: "com.example.app") == nil)
        #expect(BlockerKind(extensionBundleID: "com.example.app.WebExtension") == nil)
        #expect(BlockerKind(extensionBundleID: "") == nil)
    }
}

@Suite struct BlockerRulesTests {
    private func makeContainer() throws -> SharedContainer {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return SharedContainer(rootURL: url)
    }

    @Test func inertRuleIsValidJSONWithOneRule() throws {
        let parsed = try JSONSerialization.jsonObject(with: Data(BlockerRules.inertJSON.utf8)) as? [[String: Any]]
        #expect(parsed?.count == 1)
    }

    @Test func servesInertRulesWhenNothingWasBuilt() throws {
        let container = try makeContainer()
        let url = try BlockerRules.fileToServe(for: .privacy, in: container, fallbackDirectory: container.rootURL)
        #expect(try String(contentsOf: url, encoding: .utf8) == BlockerRules.inertJSON)
        #expect(url != container.rulesURL(for: .privacy))
    }

    @Test func servesInertRulesWithoutContainer() throws {
        let url = try BlockerRules.fileToServe(for: .general, in: nil)
        #expect(try String(contentsOf: url, encoding: .utf8) == BlockerRules.inertJSON)
    }

    @Test func servesBuiltRulesForTheRightBlocker() throws {
        let container = try makeContainer()
        try BlockerRules.write("[1]", for: .general, in: container)
        try BlockerRules.write("[2]", for: .custom, in: container)
        let general = try BlockerRules.fileToServe(for: .general, in: container)
        let custom = try BlockerRules.fileToServe(for: .custom, in: container)
        #expect(try String(contentsOf: general, encoding: .utf8) == "[1]")
        #expect(try String(contentsOf: custom, encoding: .utf8) == "[2]")
    }

    @Test func servesInertRulesWithoutAnEntitlement() throws {
        let container = try makeContainer()
        try BlockerRules.write("[1]", for: .general, in: container)
        let url = try BlockerRules.fileToServe(for: .general, in: container, entitled: false, fallbackDirectory: container.rootURL)
        #expect(try String(contentsOf: url, encoding: .utf8) == BlockerRules.inertJSON)
    }

    @Test func composesBaseAndAllowedSites() throws {
        let container = try makeContainer()
        let base = #"[{"trigger":{"url-filter":"ads"},"action":{"type":"block"}}]"# + "\n"
        try BlockerRules.writeBase(base, for: .general, in: container)

        try BlockerRules.compose(.general, allowedHosts: [], in: container)
        #expect(try String(contentsOf: container.rulesURL(for: .general), encoding: .utf8) == base)

        try BlockerRules.compose(.general, allowedHosts: ["example.org", "sub.example.com"], in: container)
        let data = try Data(contentsOf: container.rulesURL(for: .general))
        let rules = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(rules.count == 3)
        #expect((rules[0]["action"] as? [String: String])?["type"] == "block")
        let domains = rules.dropFirst().compactMap { ($0["trigger"] as? [String: Any])?["if-domain"] as? [String] }
        #expect(domains == [["*example.org"], ["*sub.example.com"]])
        #expect(rules.dropFirst().allSatisfy { ($0["action"] as? [String: String])?["type"] == "ignore-previous-rules" })

        // Removing a site again leaves no trace: the result is rebuilt from the base.
        try BlockerRules.compose(.general, allowedHosts: [], in: container)
        #expect(try String(contentsOf: container.rulesURL(for: .general), encoding: .utf8) == base)
        // The base itself is never modified.
        #expect(try String(contentsOf: container.baseRulesURL(for: .general), encoding: .utf8) == base)
    }

    @Test func composeDoesNothingWithoutABase() throws {
        let container = try makeContainer()
        try BlockerRules.compose(.privacy, allowedHosts: ["example.org"], in: container)
        #expect(!FileManager.default.fileExists(atPath: container.rulesURL(for: .privacy).path))
    }

    @Test func composeAllIgnoresAllowedSitesWhenProtectionIsOff() throws {
        let container = try makeContainer()
        for kind in BlockerKind.allCases {
            try BlockerRules.writeBase(BlockerRules.inertJSON, for: kind, in: container)
        }
        var settings = UserSettings()
        settings.allowlist = ["example.org"]
        try BlockerRules.composeAll(settings: settings, in: container)
        #expect(try String(contentsOf: container.rulesURL(for: .custom), encoding: .utf8).contains("*example.org"))
        settings.protectionEnabled = false
        try BlockerRules.composeAll(settings: settings, in: container)
        #expect(try String(contentsOf: container.rulesURL(for: .custom), encoding: .utf8) == BlockerRules.inertJSON)
    }
}
