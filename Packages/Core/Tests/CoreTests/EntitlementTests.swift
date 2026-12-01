import Foundation
import Testing
@testable import Core

@Suite struct EntitlementTests {
    private let appID = "com.example.app"
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var trialID: String { ProductID.trial(appBundleID: appID) }
    private var lifetimeID: String { ProductID.lifetime(appBundleID: appID) }
    private func days(_ count: Double) -> TimeInterval { count * 86400 }

    @Test func nothingBought() {
        let entitlement = Entitlement.from([], appBundleID: appID, now: start)
        #expect(entitlement.state(at: start) == .none)
        #expect(!entitlement.isActive(at: start))
        #expect(entitlement.trialDaysLeft(at: start) == nil)
    }

    @Test func trialIsActiveForSevenDays() {
        let entitlement = Entitlement.from([PurchaseRecord(productID: trialID, purchaseDate: start)], appBundleID: appID, now: start)
        #expect(entitlement.state(at: start) == .trial(endsAt: start + days(7)))
        #expect(entitlement.isActive(at: start + days(6.99)))
        #expect(entitlement.trialDaysLeft(at: start) == 7)
        #expect(entitlement.trialDaysLeft(at: start + days(0.5)) == 7)
        #expect(entitlement.trialDaysLeft(at: start + days(6.5)) == 1)
    }

    @Test func trialExpiresExactlyAfterSevenDays() {
        let entitlement = Entitlement(trialStartedAt: start)
        #expect(entitlement.state(at: start + days(7)) == .trialExpired)
        #expect(!entitlement.isActive(at: start + days(7)))
        #expect(!entitlement.isActive(at: start + days(30)))
        #expect(entitlement.trialDaysLeft(at: start + days(8)) == nil)
    }

    @Test func lifetimeWinsOverAnExpiredTrial() {
        let records = [
            PurchaseRecord(productID: trialID, purchaseDate: start),
            PurchaseRecord(productID: lifetimeID, purchaseDate: start + days(10)),
        ]
        let entitlement = Entitlement.from(records, appBundleID: appID, now: start + days(400))
        #expect(entitlement.state(at: start + days(400)) == .lifetime)
        #expect(entitlement.isActive(at: start + days(4000)))
    }

    @Test func refundedLifetimeFallsBackToTheTrial() {
        let records = [
            PurchaseRecord(productID: trialID, purchaseDate: start),
            PurchaseRecord(productID: lifetimeID, purchaseDate: start + days(1), revocationDate: start + days(2)),
        ]
        let during = Entitlement.from(records, appBundleID: appID, now: start + days(3))
        #expect(during.state(at: start + days(3)) == .trial(endsAt: start + days(7)))
        let after = Entitlement.from(records, appBundleID: appID, now: start + days(9))
        #expect(after.state(at: start + days(9)) == .trialExpired)
    }

    @Test func revokedTrialGivesNothing() {
        let records = [PurchaseRecord(productID: trialID, purchaseDate: start, revocationDate: start + days(1))]
        #expect(Entitlement.from(records, appBundleID: appID, now: start + days(1)).state(at: start + days(1)) == .none)
    }

    @Test func theEarliestTrialPurchaseCounts() {
        // Restoring on a second device reports the original purchase date.
        let records = [
            PurchaseRecord(productID: trialID, purchaseDate: start + days(5)),
            PurchaseRecord(productID: trialID, purchaseDate: start),
        ]
        #expect(Entitlement.from(records, appBundleID: appID, now: start + days(6)).trialEndsAt == start + days(7))
    }

    @Test func productsOfAnotherAppAreIgnored() {
        let records = [PurchaseRecord(productID: "com.other.app.lifetime", purchaseDate: start)]
        #expect(Entitlement.from(records, appBundleID: appID, now: start).state(at: start) == .none)
    }

    @Test func settingTheClockBackDoesNotReviveTheTrial() {
        let records = [PurchaseRecord(productID: trialID, purchaseDate: start)]
        let expired = Entitlement.from(records, appBundleID: appID, now: start + days(8))
        #expect(expired.state(at: start + days(8)) == .trialExpired)
        // The user sets the clock back to day 2; the stored latest date wins.
        let later = Entitlement.from(records, appBundleID: appID, previous: expired, now: start + days(2))
        #expect(later.latestSeenDate == start + days(8))
        #expect(later.state(at: start + days(2)) == .trialExpired)
        #expect(!later.isActive(at: start + days(2)))
    }

    @Test func storageRoundTripAndEffectiveSettings() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let container = SharedContainer(rootURL: url)
        #expect(container.loadEntitlement() == Entitlement())
        #expect(!container.isEntitled(at: start))
        #expect(!container.effectiveSettings(at: start).protectionEnabled)

        try container.save(Entitlement(trialStartedAt: start))
        #expect(container.isEntitled(at: start + days(1)))
        #expect(container.effectiveSettings(at: start + days(1)).protectionEnabled)
        #expect(!container.effectiveSettings(at: start + days(8)).protectionEnabled)

        // The user's own switch is respected while entitled.
        var settings = UserSettings()
        settings.protectionEnabled = false
        try container.save(settings)
        #expect(!container.effectiveSettings(at: start + days(1)).protectionEnabled)

        try Data("junk".utf8).write(to: container.entitlementURL)
        #expect(!container.isEntitled(at: start))
    }

    @Test func deactivatingLeavesTheBaseFilesAlone() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let container = SharedContainer(rootURL: url)
        try BlockerRules.writeBase("[1]", for: .general, in: container)
        try BlockerRules.composeAll(settings: UserSettings(), in: container)
        container.rulesAreActive = true
        #expect(container.rulesAreActive)

        try BlockerRules.deactivateAll(in: container)
        #expect(!container.rulesAreActive)
        #expect(try String(contentsOf: container.rulesURL(for: .general), encoding: .utf8) == BlockerRules.inertJSON)
        #expect(try String(contentsOf: container.baseRulesURL(for: .general), encoding: .utf8) == "[1]")
    }
}
