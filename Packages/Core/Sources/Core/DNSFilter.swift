import Foundation

/// The domain blocklist used by Local filtering, and where the tunnel finds it.
public enum DNSFilter {
    /// Identifier of the AdGuard DNS filter in the filter store. It is outside
    /// the range AdGuard uses for its Safari filters.
    public static let id = 100_001

    /// The address AdGuard's README recommends; hosted on GitHub Pages (GPL-3.0).
    public static let downloadURL = URL(string: "https://adguardteam.github.io/AdGuardSDNSFilter/Filters/filter.txt")!
}

/// Counts of DNS requests per day, kept on the device only.
public struct DNSCounters: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Sendable {
        public var total = 0
        public var blocked = 0

        public init(total: Int = 0, blocked: Int = 0) {
            self.total = total
            self.blocked = blocked
        }
    }

    /// Keyed by day (`2026-11-29`).
    public var days: [String: Day] = [:]

    public init() {}

    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public mutating func add(total: Int, blocked: Int, on date: Date, calendar: Calendar = .current) {
        let key = Self.dayKey(date, calendar: calendar)
        var day = days[key] ?? Day()
        day.total += total
        day.blocked += blocked
        days[key] = day
        // Keep a month; older days are dropped.
        if days.count > 31 {
            for old in days.keys.sorted().dropLast(31) {
                days.removeValue(forKey: old)
            }
        }
    }

    public func day(_ date: Date, calendar: Calendar = .current) -> Day {
        days[Self.dayKey(date, calendar: calendar)] ?? Day()
    }
}

/// What the tunnel last reported about itself, for the app's interface and for
/// diagnostics.
public struct TunnelReport: Codable, Equatable, Sendable {
    public var date: Date
    /// "running", "stopped" or "failed".
    public var state: String
    public var message: String?
    /// Resident memory of the extension in bytes when the report was written.
    public var memoryFootprint: UInt64?
    public var interface: String?

    public init(date: Date, state: String, message: String? = nil, memoryFootprint: UInt64? = nil, interface: String? = nil) {
        self.date = date
        self.state = state
        self.message = message
        self.memoryFootprint = memoryFootprint
        self.interface = interface
    }
}

extension SharedContainer {
    /// Files of DNS protection.
    public var dnsDirectory: URL { rootURL.appendingPathComponent("dns", isDirectory: true) }
    /// The blocklist the tunnel loads, as a file so it does not sit in memory.
    public var dnsFilterURL: URL { dnsDirectory.appendingPathComponent("filter.txt") }
    public var dnsCountersURL: URL { dnsDirectory.appendingPathComponent("counters.json") }
    public var tunnelReportURL: URL { dnsDirectory.appendingPathComponent("tunnel.json") }

    public func loadTunnelReport() -> TunnelReport? {
        guard let data = try? Data(contentsOf: tunnelReportURL) else { return nil }
        return try? JSONDecoder().decode(TunnelReport.self, from: data)
    }

    public func save(_ report: TunnelReport) {
        try? FileManager.default.createDirectory(at: dnsDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(report).write(to: tunnelReportURL, options: .atomic)
    }

    public func loadDNSCounters() -> DNSCounters {
        guard let data = try? Data(contentsOf: dnsCountersURL),
              let counters = try? JSONDecoder().decode(DNSCounters.self, from: data)
        else { return DNSCounters() }
        return counters
    }

    public func save(_ counters: DNSCounters) {
        try? FileManager.default.createDirectory(at: dnsDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(counters).write(to: dnsCountersURL, options: .atomic)
    }
}

extension UserSettings {
    /// Rules for the DNS filter that exempt the allowed sites and their subdomains.
    public var dnsAllowlistRules: String {
        allowlist.map { "@@||\($0)^" }.joined(separator: "\n")
    }
}
