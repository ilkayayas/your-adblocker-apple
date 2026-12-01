import Foundation

/// Everything the user can choose for Safari protection. Stored as JSON in the
/// shared container so that extensions can read it.
public struct UserSettings: Codable, Equatable, Sendable {
    /// How ads inside the YouTube player are handled in Safari.
    public struct YouTube: Codable, Equatable, Sendable {
        public var enabled = true
        /// Playback rate while an ad is showing.
        public var speed = 16.0
        public var mute = true
        public var autoSkip = true

        public init() {}
    }

    public var protectionEnabled: Bool
    public var enabledCategories: Set<FilterCategory>
    /// Regional filters picked by hand. `nil` means "follow the device languages".
    public var regionalFilterIDs: [Int]?
    /// Sites where nothing is blocked, as bare host names (`example.org`).
    public var allowlist: [String]
    public var youtube: YouTube
    public var dns: DNSProtection
    /// Developer hook for tests: extra filter rules loaded with our own list, and
    /// extra hosts treated like YouTube. Never set by the app's interface.
    public var testRules: [String]
    public var testYouTubeHosts: [String]

    public init(
        protectionEnabled: Bool = true,
        enabledCategories: Set<FilterCategory> = FilterCategory.defaultEnabled,
        regionalFilterIDs: [Int]? = nil,
        allowlist: [String] = [],
        youtube: YouTube = YouTube(),
        dns: DNSProtection = DNSProtection(),
        testRules: [String] = [],
        testYouTubeHosts: [String] = []
    ) {
        self.protectionEnabled = protectionEnabled
        self.enabledCategories = enabledCategories
        self.regionalFilterIDs = regionalFilterIDs
        self.allowlist = allowlist
        self.youtube = youtube
        self.dns = dns
        self.testRules = testRules
        self.testYouTubeHosts = testYouTubeHosts
    }

    /// Settings saved by an older version lack newer keys; missing keys get their
    /// defaults instead of discarding everything the user chose.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = UserSettings()
        protectionEnabled = try values.decodeIfPresent(Bool.self, forKey: .protectionEnabled) ?? defaults.protectionEnabled
        enabledCategories = try values.decodeIfPresent(Set<FilterCategory>.self, forKey: .enabledCategories) ?? defaults.enabledCategories
        regionalFilterIDs = try values.decodeIfPresent([Int].self, forKey: .regionalFilterIDs)
        allowlist = try values.decodeIfPresent([String].self, forKey: .allowlist) ?? []
        youtube = try values.decodeIfPresent(YouTube.self, forKey: .youtube) ?? YouTube()
        dns = try values.decodeIfPresent(DNSProtection.self, forKey: .dns) ?? DNSProtection()
        testRules = try values.decodeIfPresent([String].self, forKey: .testRules) ?? []
        testYouTubeHosts = try values.decodeIfPresent([String].self, forKey: .testYouTubeHosts) ?? []
    }

    /// Hosts on which the YouTube module runs.
    public func isYouTube(host: String) -> Bool {
        let host = host.lowercased()
        let known = ["youtube.com", "youtube-nocookie.com"] + testYouTubeHosts
        return known.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Regional filters in effect for the given device languages.
    public func effectiveRegionalFilterIDs(preferredLanguages: [String]) -> [Int] {
        regionalFilterIDs ?? RegionalFilters.filterIDs(forPreferredLanguages: preferredLanguages)
    }

    /// Filter lists to load, with the blocker each one belongs to by default.
    /// Empty when protection is off.
    public func enabledFilters(preferredLanguages: [String]) -> [(id: Int, blocker: BlockerKind)] {
        guard protectionEnabled else { return [] }
        var result: [(Int, BlockerKind)] = []
        for category in FilterCategory.allCases where enabledCategories.contains(category) {
            result += category.filterIDs.map { ($0, category.blocker) }
        }
        if enabledCategories.contains(.ads) {
            result += effectiveRegionalFilterIDs(preferredLanguages: preferredLanguages)
                .map { ($0, RegionalFilters.blocker) }
        }
        return result.map { (id: $0.0, blocker: $0.1) }
    }

    /// Whether a page host is covered by the allowed sites (the site itself or a subdomain).
    public func allows(host: String) -> Bool {
        let host = host.lowercased()
        return allowlist.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Normalizes user input such as `https://www.Example.org/path` to `example.org`.
    /// Returns nil when no host name can be found.
    public static func normalizedHost(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard var host = URLComponents(string: text)?.host, !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        guard host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        // Safari matches domains in their ASCII (Punycode) form.
        guard host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { return nil }
        return host
    }
}

extension SharedContainer {
    public var settingsURL: URL { rootURL.appendingPathComponent("settings.json") }

    /// Stored settings, or the defaults when none were saved or the file is unreadable.
    public func loadSettings() -> UserSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let settings = try? JSONDecoder().decode(UserSettings.self, from: data)
        else { return UserSettings() }
        return settings
    }

    public func save(_ settings: UserSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: settingsURL, options: .atomic)
    }
}
