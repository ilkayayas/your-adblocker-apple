import Foundation

/// User-facing filter categories and the AdGuard filter lists behind them.
/// IDs refer to AdguardTeam/FiltersRegistry.
public enum FilterCategory: String, CaseIterable, Codable, Sendable {
    case ads
    case privacy
    case social
    case cookies
    case popups
    case annoyances
    case security

    public var filterIDs: [Int] {
        switch self {
        case .ads: [2, 11]             // Base (includes EasyList), Mobile Ads
        case .privacy: [3, 25]         // Tracking Protection, Mail Tracking
        case .social: [4]              // Social Media
        case .cookies: [18]            // Cookie Notices
        case .popups: [19]             // Popups
        case .annoyances: [20, 21, 22] // Mobile App Banners, Other Annoyances, Widgets
        // Scam Blocklist by DurableNapkin (MIT). The Phishing URL Blocklist (255) is
        // not shipped: it contains OpenPhish data, whose terms forbid commercial use.
        case .security: [256]
        }
    }

    public var enabledByDefault: Bool {
        switch self {
        case .ads, .privacy, .popups, .security: true
        case .social, .cookies, .annoyances: false
        }
    }

    /// The content blocker that carries this category's rules.
    public var blocker: BlockerKind {
        switch self {
        case .ads: .general
        case .privacy: .privacy
        case .social, .cookies, .popups, .annoyances: .annoyances
        case .security: .security
        }
    }

    public static var defaultEnabled: Set<FilterCategory> {
        Set(allCases.filter(\.enabledByDefault))
    }
}

/// AdGuard's own regional ad filters, chosen from the device languages.
public enum RegionalFilters {
    /// Language code (ISO 639) to filter ID.
    public static let byLanguage: [String: Int] = [
        "tr": 13, "ru": 1, "uk": 23, "de": 6, "ja": 7, "nl": 8,
        "es": 9, "pt": 9, "fr": 16, "it": 26, "pl": 27, "zh": 224,
    ]

    /// Regional filters go to the same blocker as the ad filters.
    public static let blocker = BlockerKind.general

    public static var allFilterIDs: [Int] {
        Array(Set(byLanguage.values)).sorted()
    }

    /// Filters for a list of preferred languages such as `["tr-TR", "en-US"]`,
    /// in the order of the languages and without duplicates.
    public static func filterIDs(forPreferredLanguages languages: [String]) -> [Int] {
        var result: [Int] = []
        for language in languages {
            let code = language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
            if let id = byLanguage[code], !result.contains(id) {
                result.append(id)
            }
        }
        return result
    }
}
