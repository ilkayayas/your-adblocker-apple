import Core
import StoreKit
import StoreKitTest
import XCTest
@testable import App

/// Purchases against the local StoreKit configuration (no App Store involved).
@MainActor
final class StoreTests: XCTestCase {
    private var session: SKTestSession!
    private var container: SharedContainer!
    private var store: Store!
    private let appID = "com.ilkayayas.youradblocker"

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "Products")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        container = SharedContainer(rootURL: root)
        // A development override would hide what StoreKit reports.
        UserDefaults.standard.removeObject(forKey: "debugEntitlement")
        store = Store(container: container, appBundleID: appID)
        await store.loadProducts()
    }

    override func tearDown() async throws {
        session.clearTransactions()
    }

    func testProductsFollowTheNamingRule() {
        XCTAssertEqual(store.trialProduct?.displayName, "7-Day Trial")
        XCTAssertEqual(store.trialProduct?.price, 0)
        XCTAssertEqual(store.trialProduct?.type, .nonConsumable)
        XCTAssertEqual(store.lifetimeProduct?.displayName, "Lifetime Access")
        XCTAssertEqual(store.lifetimeProduct?.price, 9.99)
        XCTAssertEqual(store.lifetimeProduct?.type, .nonConsumable)
    }

    func testNothingBought() async {
        await store.refresh()
        XCTAssertEqual(store.state(), .none)
        XCTAssertFalse(container.isEntitled())
    }

    func testStartingTheTrial() async throws {
        var rebuilds = 0
        store.onChange = { rebuilds += 1 }
        await store.startTrial()
        guard case .trial(let endsAt) = store.state() else {
            return XCTFail("Expected a running trial, got \(store.state())")
        }
        let length = endsAt.timeIntervalSinceNow
        XCTAssertEqual(length, 7 * 86400, accuracy: 120)
        XCTAssertTrue(container.isEntitled(), "Extensions must see the trial")
        XCTAssertEqual(rebuilds, 1)
    }

    func testBuyingLifetime() async {
        await store.buyLifetime()
        XCTAssertEqual(store.state(), .lifetime)
        XCTAssertTrue(container.loadEntitlement().lifetimePurchased)
    }

    func testRefundTakesLifetimeAway() async throws {
        await store.buyLifetime()
        XCTAssertEqual(store.state(), .lifetime)
        let transaction = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == store.lifetimeID })
        try session.refundTransaction(identifier: transaction.identifier)
        // The refund reaches StoreKit's entitlements a moment later.
        for _ in 0..<50 where store.state() != .none {
            try await Task.sleep(for: .milliseconds(200))
            await store.refresh()
        }
        XCTAssertEqual(store.state(), .none)
        XCTAssertFalse(container.isEntitled())
    }

    func testRestoreFindsEarlierPurchases() async {
        await store.buyLifetime()
        // A fresh install: nothing stored locally, the purchase is still on the account.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let freshContainer = SharedContainer(rootURL: root)
        let fresh = Store(container: freshContainer, appBundleID: appID)
        XCTAssertEqual(fresh.state(), .none)
        await fresh.refresh()
        XCTAssertEqual(fresh.state(), .lifetime)
        XCTAssertTrue(freshContainer.isEntitled())
    }

    func testFailedPurchaseChangesNothing() async {
        session.failTransactionsEnabled = true
        session.failureError = .paymentNotAllowed
        await store.buyLifetime()
        XCTAssertEqual(store.state(), .none)
        XCTAssertNotNil(store.lastError)
        session.failTransactionsEnabled = false
    }
}
