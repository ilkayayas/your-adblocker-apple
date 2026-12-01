import Foundation

/// What the user has paid for, as far as this device knows. Written by the app
/// from verified StoreKit transactions and read by every extension; extensions
/// never talk to the App Store themselves.
public struct Entitlement: Codable, Equatable, Sendable {
    /// Length of the free trial.
    public static let trialDuration: TimeInterval = 7 * 24 * 3600

    public enum State: Equatable, Sendable {
        /// Lifetime access was bought.
        case lifetime
        /// The free trial is running until the given date.
        case trial(endsAt: Date)
        /// The free trial was used and is over.
        case trialExpired
        /// Nothing was started or bought.
        case none

        public var isActive: Bool {
            switch self {
            case .lifetime, .trial: true
            case .trialExpired, .none: false
            }
        }
    }

    /// Purchase date of the price-0 trial product. It comes from the App Store,
    /// so it follows the Apple Account and survives reinstalling.
    public var trialStartedAt: Date?
    public var lifetimePurchased: Bool
    /// The latest time this device has seen. Setting the clock back does not
    /// bring an expired trial back.
    public var latestSeenDate: Date?

    public init(trialStartedAt: Date? = nil, lifetimePurchased: Bool = false, latestSeenDate: Date? = nil) {
        self.trialStartedAt = trialStartedAt
        self.lifetimePurchased = lifetimePurchased
        self.latestSeenDate = latestSeenDate
    }

    public var trialEndsAt: Date? {
        trialStartedAt?.addingTimeInterval(Self.trialDuration)
    }

    public func state(at now: Date) -> State {
        if lifetimePurchased { return .lifetime }
        guard let trialEndsAt else { return .none }
        let effectiveNow = max(now, latestSeenDate ?? now)
        return effectiveNow < trialEndsAt ? .trial(endsAt: trialEndsAt) : .trialExpired
    }

    public func isActive(at now: Date) -> Bool {
        state(at: now).isActive
    }

    /// Whole days left in the trial, rounded up; nil outside a trial.
    public func trialDaysLeft(at now: Date) -> Int? {
        guard case .trial(let endsAt) = state(at: now) else { return nil }
        let effectiveNow = max(now, latestSeenDate ?? now)
        return max(1, Int((endsAt.timeIntervalSince(effectiveNow) / 86400).rounded(.up)))
    }
}

/// One verified App Store transaction, reduced to what the entitlement needs.
public struct PurchaseRecord: Equatable, Sendable {
    public var productID: String
    public var purchaseDate: Date
    /// Set when the purchase was refunded or revoked.
    public var revocationDate: Date?

    public init(productID: String, purchaseDate: Date, revocationDate: Date? = nil) {
        self.productID = productID
        self.purchaseDate = purchaseDate
        self.revocationDate = revocationDate
    }
}

public enum ProductID {
    /// Non-consumable at price 0, named "7-Day Trial" (App Review Guideline 3.1.1).
    public static func trial(appBundleID: String) -> String { appBundleID + ".trial7day" }
    /// Non-consumable "Lifetime Access".
    public static func lifetime(appBundleID: String) -> String { appBundleID + ".lifetime" }
}

extension Entitlement {
    /// Builds the entitlement from the user's transactions.
    /// - Parameters:
    ///   - records: verified transactions; unverified ones must not be passed in.
    ///   - previous: the stored entitlement, for the clock check.
    public static func from(
        _ records: [PurchaseRecord],
        appBundleID: String,
        previous: Entitlement? = nil,
        now: Date
    ) -> Entitlement {
        let valid = records.filter { $0.revocationDate == nil }
        let trialStart = valid
            .filter { $0.productID == ProductID.trial(appBundleID: appBundleID) }
            .map(\.purchaseDate)
            .min()
        let lifetime = valid.contains { $0.productID == ProductID.lifetime(appBundleID: appBundleID) }
        return Entitlement(
            trialStartedAt: trialStart,
            lifetimePurchased: lifetime,
            latestSeenDate: max(now, previous?.latestSeenDate ?? now)
        )
    }
}

extension SharedContainer {
    public var entitlementURL: URL { rootURL.appendingPathComponent("entitlement.json") }

    /// The stored entitlement; nothing bought when the file is missing or unreadable.
    public func loadEntitlement() -> Entitlement {
        guard let data = try? Data(contentsOf: entitlementURL),
              let entitlement = try? JSONDecoder().decode(Entitlement.self, from: data)
        else { return Entitlement() }
        return entitlement
    }

    public func save(_ entitlement: Entitlement) throws {
        try JSONEncoder().encode(entitlement).write(to: entitlementURL, options: .atomic)
    }

    /// Whether protection may run right now.
    public func isEntitled(at now: Date = Date()) -> Bool {
        loadEntitlement().isActive(at: now)
    }

    /// The user's settings with protection forced off while nothing is paid for.
    /// Everything that builds or applies rules uses this.
    public func effectiveSettings(at now: Date = Date()) -> UserSettings {
        var settings = loadSettings()
        if !isEntitled(at: now) {
            settings.protectionEnabled = false
        }
        return settings
    }

    private var rulesActiveURL: URL { blockersDirectory.appendingPathComponent("active") }

    /// Whether the files Safari last got contain real rules. Lets an extension
    /// notice that a trial ended while the app was not running.
    public var rulesAreActive: Bool {
        get { FileManager.default.fileExists(atPath: rulesActiveURL.path) }
        nonmutating set {
            if newValue {
                try? FileManager.default.createDirectory(at: blockersDirectory, withIntermediateDirectories: true)
                try? Data().write(to: rulesActiveURL)
            } else {
                try? FileManager.default.removeItem(at: rulesActiveURL)
            }
        }
    }
}

extension BlockerRules {
    /// Replaces the files Safari reads with the inert rule, leaving the converted
    /// base files in place. Used when the entitlement ends.
    public static func deactivateAll(in container: SharedContainer) throws {
        for kind in BlockerKind.allCases {
            try write(inertJSON, for: kind, in: container)
        }
        container.rulesAreActive = false
    }
}
