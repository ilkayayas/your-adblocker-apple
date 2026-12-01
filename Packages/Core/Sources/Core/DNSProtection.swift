import Foundation

/// A public DNS service that filters ads and trackers on its own servers.
/// Used by Native mode, where the system sends encrypted DNS straight to it.
public struct DNSProvider: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// DNS-over-HTTPS endpoint.
    public var url: String

    public init(id: String, name: String, url: String) {
        self.id = id
        self.name = name
        self.url = url
    }

    /// Suggestions shown in Native mode. Only services whose published terms do
    /// not restrict offering them are listed;
    /// they are run by others and are not affiliated with this app. AdGuard
    /// DNS and Control D are left out until they give written permission.
    /// Checked on 2026-11-29 from a Turkish network: answers, and blocks ad domains.
    public static let all: [DNSProvider] = [
        DNSProvider(id: "libredns", name: "LibreDNS", url: "https://doh.libredns.gr/noads"),
    ]

    public static let customID = "custom"
}

/// The user's choices for DNS protection, which covers all apps and browsers.
public struct DNSProtection: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable, CaseIterable {
        /// Filtering on the device through a DNS-only tunnel, with our lists.
        case local
        /// The system's encrypted DNS points at a filtering provider.
        case native
    }

    public var enabled = false
    public var mode = Mode.local
    /// Empty until the user chooses a service; nothing is preselected.
    public var providerID = ""
    /// DNS-over-HTTPS address typed by the user, used with `DNSProvider.customID`.
    public var customURL = ""
    /// Names of Wi-Fi networks on which DNS protection is switched off.
    public var wifiExceptions: [String] = []

    public init() {}

    /// The DNS-over-HTTPS address Native mode should use; nil when no service is
    /// chosen or the custom address is not a valid https URL.
    public var nativeServerURL: URL? {
        if providerID == DNSProvider.customID {
            return Self.validatedDoHURL(customURL)
        }
        return DNSProvider.all.first { $0.id == providerID }.flatMap { URL(string: $0.url) }
    }

    public static func validatedDoHURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host, host.contains("."),
              let url = components.url
        else { return nil }
        return url
    }

    /// Adds a network name; empty names and duplicates are ignored.
    public mutating func addWiFiException(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !wifiExceptions.contains(trimmed) else { return }
        wifiExceptions.append(trimmed)
        wifiExceptions.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}
