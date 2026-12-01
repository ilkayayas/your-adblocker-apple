import Core
import Foundation
import Observation
import StoreKit

/// Purchases with StoreKit 2: a price-0 "7-Day Trial" and "Lifetime Access",
/// both non-consumable. Transactions are verified on the device; the result is
/// stored in the shared container, where the extensions read it. There is no
/// server.
@MainActor
@Observable
final class Store {
    private(set) var entitlement: Entitlement
    private(set) var trialProduct: Product?
    private(set) var lifetimeProduct: Product?
    private(set) var productsLoaded = false
    private(set) var isWorking = false
    private(set) var lastError: String?

    /// Called after the entitlement changed, to rebuild the rules.
    var onChange: (@MainActor () async -> Void)?

    private let container: SharedContainer?
    private let appBundleID: String
    private var updates: Task<Void, Never>?

    init(container: SharedContainer? = .appGroup(), appBundleID: String = Bundle.main.bundleIdentifier ?? "") {
        self.container = container
        self.appBundleID = appBundleID
        entitlement = container?.loadEntitlement() ?? Entitlement()
    }

    var trialID: String { ProductID.trial(appBundleID: appBundleID) }
    var lifetimeID: String { ProductID.lifetime(appBundleID: appBundleID) }

    func state(at date: Date = Date()) -> Entitlement.State { entitlement.state(at: date) }

    /// Starts listening for transactions (purchases on other devices, refunds)
    /// and loads the current state.
    func start() async {
        if updates == nil {
            updates = Task { [weak self] in
                for await update in Transaction.updates {
                    if case .verified(let transaction) = update {
                        await transaction.finish()
                    }
                    await self?.refresh()
                }
            }
        }
        await loadProducts()
        await refresh()
    }

    func loadProducts() async {
        let products = (try? await Product.products(for: [trialID, lifetimeID])) ?? []
        trialProduct = products.first { $0.id == trialID }
        lifetimeProduct = products.first { $0.id == lifetimeID }
        productsLoaded = true
    }

    /// Recomputes the entitlement from the verified transactions the App Store
    /// reports for this Apple Account.
    func refresh() async {
        #if DEBUG
        if let override = DebugEntitlement.stored {
            await apply(override.entitlement(now: Date()))
            return
        }
        #endif
        var records: [PurchaseRecord] = []
        for await result in Transaction.currentEntitlements {
            // Unverified transactions are ignored.
            guard case .verified(let transaction) = result else { continue }
            records.append(PurchaseRecord(
                productID: transaction.productID,
                purchaseDate: transaction.originalPurchaseDate,
                revocationDate: transaction.revocationDate
            ))
        }
        await apply(Entitlement.from(records, appBundleID: appBundleID, previous: entitlement, now: Date()))
    }

    private func apply(_ new: Entitlement) async {
        let wasActive = entitlement.isActive(at: Date())
        let changed = new.trialStartedAt != entitlement.trialStartedAt || new.lifetimePurchased != entitlement.lifetimePurchased
        entitlement = new
        try? container?.save(new)
        if changed || wasActive != new.isActive(at: Date()) {
            await onChange?()
        }
    }

    func startTrial() async {
        await purchase(trialProduct)
    }

    func buyLifetime() async {
        await purchase(lifetimeProduct)
    }

    private func purchase(_ product: Product?) async {
        guard let product, !isWorking else { return }
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh()
            case .success(.unverified):
                lastError = String(localized: "The purchase could not be verified.")
            case .userCancelled, .pending:
                break
            @unknown default:
                break
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// "Restore Purchases": asks the App Store for this account's transactions.
    func restore() async {
        guard !isWorking else { return }
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        do {
            try await AppStore.sync()
        } catch {
            lastError = error.localizedDescription
        }
        await refresh()
    }
}

#if DEBUG
/// Development builds only: a fixed entitlement for tests and for devices where
/// the products are not set up in App Store Connect yet. Set with the launch
/// argument `-grantEntitlement lifetime|trial|expired|none|store`; it stays until
/// `store` hands control back to StoreKit. Not compiled into release builds.
enum DebugEntitlement: String {
    case lifetime, trial, expired, none

    private static let key = "debugEntitlement"

    static var stored: DebugEntitlement? {
        UserDefaults.standard.string(forKey: key).flatMap(DebugEntitlement.init(rawValue:))
    }

    static func store(_ value: String) {
        if value == "store" {
            UserDefaults.standard.removeObject(forKey: key)
        } else if DebugEntitlement(rawValue: value) != nil {
            UserDefaults.standard.set(value, forKey: key)
        }
    }

    func entitlement(now: Date) -> Entitlement {
        switch self {
        case .lifetime: Entitlement(lifetimePurchased: true, latestSeenDate: now)
        case .trial: Entitlement(trialStartedAt: now.addingTimeInterval(-2 * 86400), latestSeenDate: now)
        case .expired: Entitlement(trialStartedAt: now.addingTimeInterval(-8 * 86400), latestSeenDate: now)
        case .none: Entitlement(latestSeenDate: now)
        }
    }
}
#endif
