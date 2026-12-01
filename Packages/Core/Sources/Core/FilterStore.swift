import Foundation

/// What we know about one downloaded filter list.
public struct FilterIndexEntry: Codable, Equatable, Sendable {
    public var version: String?
    public var etag: String?
    /// Name of the source the ETag belongs to.
    public var source: String?
    public var fetchedAt: Date
    public var expires: TimeInterval

    public init(version: String?, etag: String?, source: String?, fetchedAt: Date, expires: TimeInterval) {
        self.version = version
        self.etag = etag
        self.source = source
        self.fetchedAt = fetchedAt
        self.expires = expires
    }

    public func isDue(at date: Date) -> Bool {
        date >= fetchedAt.addingTimeInterval(expires)
    }
}

public struct FilterIndex: Codable, Equatable, Sendable {
    public var entries: [Int: FilterIndexEntry] = [:]
    /// Last time an update check ran, whatever its outcome.
    public var lastCheck: Date?

    public init() {}
}

/// Filter list texts: downloaded copies in the shared container, with the
/// snapshot bundled in the app as fallback.
public struct FilterStore: Sendable {
    public let container: SharedContainer
    /// Folder with `<id>.txt` files shipped inside the app.
    public let snapshotDirectory: URL?
    /// When the bundled snapshot was fetched; lists without a downloaded copy
    /// count as fetched at this time.
    public let snapshotDate: Date?

    public init(container: SharedContainer, snapshotDirectory: URL?, snapshotDate: Date? = nil) {
        self.container = container
        self.snapshotDirectory = snapshotDirectory
        self.snapshotDate = snapshotDate
    }

    /// Reads `fetchedAt` from the manifest written by scripts/update-snapshot.sh.
    public static func snapshotDate(manifestURL: URL?) -> Date? {
        guard let manifestURL, let data = try? Data(contentsOf: manifestURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = object["fetchedAt"] as? String
        else { return nil }
        return ISO8601DateFormatter().date(from: text)
    }

    /// Whether a list should be downloaded again at the given time.
    public func isDue(_ id: Int, index: FilterIndex, at date: Date) -> Bool {
        if let entry = index.entries[id] { return entry.isDue(at: date) }
        if let snapshotDate, snapshotDirectory != nil,
           FileManager.default.fileExists(atPath: snapshotDirectory!.appendingPathComponent("\(id).txt").path) {
            return date >= snapshotDate.addingTimeInterval(FilterListHeader.defaultExpires)
        }
        return true
    }

    public var directory: URL { container.rootURL.appendingPathComponent("filters", isDirectory: true) }
    public var indexURL: URL { directory.appendingPathComponent("index.json") }

    public func downloadedURL(for id: Int) -> URL { directory.appendingPathComponent("\(id).txt") }

    /// The newest text we have for a list: the downloaded copy, else the snapshot.
    public func text(for id: Int) -> String? {
        if let text = try? String(contentsOf: downloadedURL(for: id), encoding: .utf8) {
            return text
        }
        if let url = snapshotDirectory?.appendingPathComponent("\(id).txt") {
            return try? String(contentsOf: url, encoding: .utf8)
        }
        return nil
    }

    public func loadIndex() -> FilterIndex {
        guard let data = try? Data(contentsOf: indexURL),
              let index = try? JSONDecoder().decode(FilterIndex.self, from: data)
        else { return FilterIndex() }
        return index
    }

    public func save(_ index: FilterIndex) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(index).write(to: indexURL, options: .atomic)
    }

    /// Atomically replaces the downloaded copy of a list.
    public func install(_ text: String, for id: Int) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: downloadedURL(for: id), options: .atomic)
    }
}
