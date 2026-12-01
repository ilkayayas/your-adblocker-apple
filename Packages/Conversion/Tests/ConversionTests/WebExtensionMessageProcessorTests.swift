import Foundation
import Testing
@testable import Conversion
import Core

@Suite struct WebExtensionMessageProcessorTests {
    private func makeProcessor(advancedRules: [String] = [], settings: UserSettings = UserSettings()) throws -> WebExtensionMessageProcessor {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let container = SharedContainer(rootURL: root)
        try container.save(settings)
        try container.save(Entitlement(lifetimePurchased: true))
        for kind in BlockerKind.allCases {
            try BlockerRules.writeBase(BlockerRules.inertJSON, for: kind, in: container)
        }
        try BlockerRules.composeAll(settings: settings, in: container)
        try AdvancedRulesEngine.build(rules: advancedRules, in: container)
        return WebExtensionMessageProcessor(container: container, appVersion: "1.2.3")
    }

    private let scriptlet = "example.org#%#//scriptlet('set-constant', 'adsEnabled', 'false')"
    private let extendedCSS = "example.org#?#.banner:has-text(Sponsored)"

    @Test func lookupReturnsAdvancedRulesForThePage() throws {
        let processor = try makeProcessor(advancedRules: [scriptlet, extendedCSS])
        let reply = processor.handle(["type": "lookup", "url": "https://www.example.org/page"]).reply
        let payload = try #require(reply["payload"] as? [String: Any])
        let scriptlets = try #require(payload["scriptlets"] as? [[String: Any]])
        #expect(scriptlets.first?["name"] as? String == "set-constant")
        #expect(scriptlets.first?["args"] as? [String] == ["adsEnabled", "false"])
        #expect((payload["extendedCss"] as? [String])?.isEmpty == false)
        #expect(payload["engineTimestamp"] is Double)

        let other = processor.handle(["type": "lookup", "url": "https://other.example/"]).reply
        let otherPayload = other["payload"] as? [String: Any]
        #expect((otherPayload?["scriptlets"] as? [[String: Any]] ?? []).isEmpty)
    }

    @Test func lookupCarriesTheYouTubeConfigurationForTheTopFrameOnly() throws {
        let processor = try makeProcessor()
        let top = processor.handle(["type": "lookup", "url": "https://www.youtube.com/watch?v=x"]).reply
        let config = try #require(top["youtube"] as? [String: Any])
        #expect(config["enabled"] as? Bool == true)
        #expect(config["autoSkip"] as? Bool == true)
        let frame = processor.handle(["type": "lookup", "url": "https://www.youtube.com/embed/x", "topUrl": "https://example.org/"]).reply
        #expect(frame["youtube"] == nil)
        #expect(processor.handle(["type": "lookup", "url": "https://example.org/"]).reply["youtube"] == nil)

        var disabled = UserSettings()
        disabled.youtube.enabled = false
        #expect(try makeProcessor(settings: disabled).handle(["type": "lookup", "url": "https://www.youtube.com/"]).reply["youtube"] == nil)
    }

    @Test func lookupIsEmptyWhenProtectionIsOffOrTheSiteIsAllowed() throws {
        var off = UserSettings()
        off.protectionEnabled = false
        #expect(try makeProcessor(advancedRules: [scriptlet], settings: off)
            .handle(["type": "lookup", "url": "https://example.org/"]).reply.isEmpty)

        var allowed = UserSettings()
        allowed.allowlist = ["example.org"]
        let processor = try makeProcessor(advancedRules: [scriptlet], settings: allowed)
        #expect(processor.handle(["type": "lookup", "url": "https://example.org/"]).reply.isEmpty)
        // A frame of another site inside an allowed page is left alone too.
        #expect(processor.handle(["type": "lookup", "url": "https://ads.example.net/frame", "topUrl": "https://www.example.org/"]).reply.isEmpty)
    }

    @Test func siteStateDescribesThePage() throws {
        var settings = UserSettings()
        settings.allowlist = ["allowed.example"]
        let processor = try makeProcessor(settings: settings)

        let normal = processor.handle(["type": "siteState", "url": "https://www.example.org/a?b=c"]).reply
        #expect(normal["host"] as? String == "example.org")
        #expect(normal["allowed"] as? Bool == false)
        #expect(normal["protectionEnabled"] as? Bool == true)
        #expect(normal["appVersion"] as? String == "1.2.3")
        #expect((normal["lists"] as? [Int])?.contains(2) == true)
        #expect((normal["youtube"] as? [String: Any])?["enabled"] as? Bool == false)

        let allowed = processor.handle(["type": "siteState", "url": "https://news.allowed.example/"]).reply
        #expect(allowed["allowed"] as? Bool == true)

        let youtube = processor.handle(["type": "siteState", "url": "https://m.youtube.com/watch?v=x"]).reply
        let config = try #require(youtube["youtube"] as? [String: Any])
        #expect(config["enabled"] as? Bool == true)
        #expect(config["speed"] as? Double == 16)

        let internalPage = processor.handle(["type": "siteState", "url": "about:blank"]).reply
        #expect(internalPage["host"] == nil)
    }

    @Test func allowingASiteUpdatesSettingsAndEveryBlocker() throws {
        let processor = try makeProcessor()
        let result = processor.handle(["type": "setSiteAllowed", "url": "https://www.example.org/page", "allowed": true])
        #expect(result.reply["ok"] as? Bool == true)
        #expect(result.reload == BlockerKind.allCases)
        #expect(processor.container.loadSettings().allowlist == ["example.org"])
        for kind in BlockerKind.allCases {
            let text = try String(contentsOf: processor.container.rulesURL(for: kind), encoding: .utf8)
            #expect(text.contains("*example.org"), "\(kind)")
        }

        // Allowing it again changes nothing and asks for no reload.
        let again = processor.handle(["type": "setSiteAllowed", "url": "https://example.org/", "allowed": true])
        #expect(again.reload.isEmpty)

        let removed = processor.handle(["type": "setSiteAllowed", "url": "https://example.org/", "allowed": false])
        #expect(removed.reload == BlockerKind.allCases)
        #expect(processor.container.loadSettings().allowlist.isEmpty)
        let text = try String(contentsOf: processor.container.rulesURL(for: .general), encoding: .utf8)
        #expect(text == BlockerRules.inertJSON)
    }

    @Test func blockingAgainOnASubdomainRemovesTheCoveringEntry() throws {
        var settings = UserSettings()
        settings.allowlist = ["example.org"]
        let processor = try makeProcessor(settings: settings)
        _ = processor.handle(["type": "setSiteAllowed", "url": "https://news.example.org/", "allowed": false])
        #expect(processor.container.loadSettings().allowlist.isEmpty)
    }

    @Test func whenTheTrialEndsTheRulesAreTakenAwayOnce() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let processor = try makeProcessor(advancedRules: [scriptlet])
        try processor.container.save(Entitlement(trialStartedAt: start))
        try BlockerRules.writeBase("[1]", for: .general, in: processor.container)
        try BlockerRules.composeAll(settings: UserSettings(), in: processor.container)
        processor.container.rulesAreActive = true

        // During the trial everything works and nothing is reloaded.
        let during = processor.handle(["type": "lookup", "url": "https://example.org/"], now: start + 86400)
        #expect(during.reply["payload"] != nil)
        #expect(during.reload.isEmpty)

        // First page load after the trial: no advanced rules, blockers emptied and reloaded.
        let after = processor.handle(["type": "lookup", "url": "https://example.org/"], now: start + 8 * 86400)
        #expect(after.reply.isEmpty)
        #expect(after.reload == BlockerKind.allCases)
        #expect(try String(contentsOf: processor.container.rulesURL(for: .general), encoding: .utf8) == BlockerRules.inertJSON)

        // Later page loads do not reload again.
        let later = processor.handle(["type": "lookup", "url": "https://example.org/"], now: start + 9 * 86400)
        #expect(later.reload.isEmpty)

        let state = processor.handle(["type": "siteState", "url": "https://example.org/"], now: start + 9 * 86400).reply
        #expect(state["entitled"] as? Bool == false)
        #expect(state["protectionEnabled"] as? Bool == false)
        let change = processor.handle(["type": "setSiteAllowed", "url": "https://example.org/", "allowed": true], now: start + 9 * 86400)
        #expect(change.reply["ok"] as? Bool == false)
        #expect(processor.container.loadSettings().allowlist.isEmpty)
    }

    @Test func unsupportedPagesAndUnknownMessagesAreRejected() throws {
        let processor = try makeProcessor()
        #expect(processor.handle(["type": "setSiteAllowed", "url": "about:blank", "allowed": true]).reply["ok"] as? Bool == false)
        #expect(processor.handle(["type": "nope"]).reply["error"] != nil)
    }
}
