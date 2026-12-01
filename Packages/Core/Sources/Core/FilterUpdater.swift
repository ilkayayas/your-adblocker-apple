import Foundation

/// A place to download filter lists from.
public struct FilterSource: Equatable, Sendable {
    public var name: String
    /// URL of a list is `<base>/<id>_optimized.txt`.
    public var filtersBaseURL: URL

    public init(name: String, filtersBaseURL: URL) {
        self.name = name
        self.filtersBaseURL = filtersBaseURL
    }

    /// Where this source has the list, or nil when it does not carry it. The DNS
    /// blocklist lives at its own address and only the first source serves it.
    public func url(for id: Int) -> URL? {
        if id == DNSFilter.id {
            return name == "github" ? DNSFilter.downloadURL : nil
        }
        return filtersBaseURL.appendingPathComponent("\(id)_optimized.txt")
    }

    /// Sources in the order they are tried. GitHub comes first because
    /// `filters.adtidy.org` is unreachable on some networks.
    public static var defaults: [FilterSource] {
        #if os(macOS)
        let registryPath = "platforms/extension/safari/filters"
        let adguardPath = "extension/safari/filters"
        #else
        let registryPath = "platforms/ios/filters"
        let adguardPath = "ios/filters"
        #endif
        return [
            FilterSource(name: "github", filtersBaseURL: URL(string: "https://raw.githubusercontent.com/AdguardTeam/FiltersRegistry/master/\(registryPath)")!),
            FilterSource(name: "jsdelivr", filtersBaseURL: URL(string: "https://cdn.jsdelivr.net/gh/AdguardTeam/FiltersRegistry@master/\(registryPath)")!),
            FilterSource(name: "adguard", filtersBaseURL: URL(string: "https://filters.adtidy.org/\(adguardPath)")!),
        ]
    }
}

public enum FetchResult: Equatable, Sendable {
    case notModified
    case data(Data, etag: String?)
}

/// Minimal HTTP client; the app uses URLSession, tests use a fake.
public protocol HTTPFetching: Sendable {
    /// Performs a GET, sending `If-None-Match` when an ETag is given.
    /// Throws on network errors and on status codes other than 200 and 304.
    func fetch(_ url: URL, etag: String?) async throws -> FetchResult
}

public struct URLSessionFetcher: HTTPFetching {
    public struct HTTPError: Error, Equatable { public let status: Int }

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetch(_ url: URL, etag: String?) async throws -> FetchResult {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        switch http?.statusCode {
        case 304: return .notModified
        case 200: return .data(data, etag: http?.value(forHTTPHeaderField: "ETag"))
        default: throw HTTPError(status: http?.statusCode ?? -1)
        }
    }
}

/// Downloads filter lists that are due, never more often than every 6 hours.
public struct FilterUpdater: Sendable {
    public struct Report: Equatable, Sendable {
        /// The check did not run because the last one was less than 6 hours ago.
        public var skippedTooSoon = false
        public var updated: [Int] = []
        public var unchanged: [Int] = []
        public var failed: [Int] = []

        public init() {}
    }

    public static let minimumInterval: TimeInterval = 6 * 3600

    public var store: FilterStore
    public var sources: [FilterSource]
    public var fetcher: any HTTPFetching
    public var now: @Sendable () -> Date

    public init(
        store: FilterStore,
        sources: [FilterSource] = FilterSource.defaults,
        fetcher: any HTTPFetching = URLSessionFetcher(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.sources = sources
        self.fetcher = fetcher
        self.now = now
    }

    /// Lists without a downloaded copy or whose copy has expired.
    public func dueLists(among ids: [Int]) -> [Int] {
        let index = store.loadIndex()
        let date = now()
        return ids.filter { store.isDue($0, index: index, at: date) }
    }

    /// - Parameter force: set by an explicit "Update now"; skips the 6-hour wait
    ///   and the per-list expiry, but still uses conditional requests.
    public func update(ids: [Int], force: Bool = false) async -> Report {
        var report = Report()
        var index = store.loadIndex()
        let start = now()
        if !force, let last = index.lastCheck, start.timeIntervalSince(last) < Self.minimumInterval {
            report.skippedTooSoon = true
            return report
        }

        for id in ids {
            if !force, !store.isDue(id, index: index, at: start) {
                report.unchanged.append(id)
                continue
            }
            switch await download(id, known: index.entries[id]) {
            case .updated(let entry):
                index.entries[id] = entry
                report.updated.append(id)
            case .notModified:
                index.entries[id]?.fetchedAt = start
                report.unchanged.append(id)
            case .failed:
                report.failed.append(id)
            }
        }
        index.lastCheck = start
        try? store.save(index)
        return report
    }

    private enum Outcome {
        case updated(FilterIndexEntry)
        case notModified
        case failed
    }

    private func download(_ id: Int, known: FilterIndexEntry?) async -> Outcome {
        for source in sources {
            // An ETag is only meaningful for the source it came from, and only
            // while we still have the file it describes.
            let hasFile = FileManager.default.fileExists(atPath: store.downloadedURL(for: id).path)
            let etag = (known?.source == source.name && hasFile) ? known?.etag : nil
            guard let url = source.url(for: id), let result = try? await fetcher.fetch(url, etag: etag) else { continue }
            switch result {
            case .notModified:
                return .notModified
            case .data(let data, let newETag):
                guard let text = String(data: data, encoding: .utf8),
                      Self.looksLikeFilterList(text),
                      FilterListHeader.checksumIsValid(text) != false,
                      (try? store.install(text, for: id)) != nil
                else { continue }
                let header = FilterListHeader(text: text)
                return .updated(FilterIndexEntry(
                    version: header.version,
                    etag: newETag,
                    source: source.name,
                    fetchedAt: now(),
                    expires: header.expires ?? FilterListHeader.defaultExpires
                ))
            }
        }
        return .failed
    }

    /// Guards against HTML error pages and block pages served with status 200.
    static func looksLikeFilterList(_ text: String) -> Bool {
        let head = text.prefix(2000)
        return head.contains("! Title:") && !head.lowercased().contains("<html")
    }
}
