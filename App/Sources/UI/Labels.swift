import Core
import SwiftUI

extension FilterCategory {
    var title: LocalizedStringKey {
        switch self {
        case .ads: "Ads"
        case .privacy: "Trackers"
        case .social: "Social media widgets"
        case .cookies: "Cookie notices"
        case .popups: "Pop-ups"
        case .annoyances: "Other annoyances"
        case .security: "Scam sites"
        }
    }

    var subtitle: LocalizedStringKey {
        switch self {
        case .ads: "Banners, video ads and sponsored content"
        case .privacy: "Analytics and tracking scripts"
        case .social: "Like and share buttons, embedded feeds"
        case .cookies: "Cookie consent banners"
        case .popups: "Pop-up windows and overlays"
        case .annoyances: "App banners, chat widgets, newsletter prompts"
        case .security: "Known scam and fraud pages"
        }
    }

    var symbol: String {
        switch self {
        case .ads: "rectangle.badge.xmark"
        case .privacy: "eye.slash"
        case .social: "bubble.left.and.bubble.right"
        case .cookies: "checklist"
        case .popups: "macwindow.on.rectangle"
        case .annoyances: "bell.slash"
        case .security: "exclamationmark.shield"
        }
    }
}

extension BlockerKind {
    /// Name of the blocker as it appears in Safari's settings.
    var title: LocalizedStringKey {
        switch self {
        case .general: "Ads"
        case .privacy: "Privacy"
        case .security: "Security"
        case .annoyances: "Annoyances"
        case .other: "Other"
        case .custom: "Custom"
        }
    }
}

enum RegionalFilterNames {
    /// Languages covered by a regional filter, named in the user's language,
    /// e.g. "Spanish, Portuguese".
    static func name(for filterID: Int, locale: Locale = .current) -> String {
        let codes = RegionalFilters.byLanguage.filter { $0.value == filterID }.keys.sorted()
        let names = codes.compactMap { locale.localizedString(forLanguageCode: $0) }
        // Capitalize with the user's locale: Turkish needs "İ" for "i".
        return names.map { $0.prefix(1).uppercased(with: locale) + $0.dropFirst() }
            .sorted { $0.compare($1, locale: locale) == .orderedAscending }
            .joined(separator: ", ")
    }
}
