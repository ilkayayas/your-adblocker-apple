import CryptoKit
import Foundation
import Testing
@testable import Core

private func makeList(version: String = "1.0", expires: String = "5 days (update frequency)", rules: [String] = ["||ads.example^"], validChecksum: Bool = true) -> String {
    let body = (["! Title: Test filter", "! Version: \(version)", "! Expires: \(expires)"] + rules).joined(separator: "\r\n") + "\r\n"
    let normalized = body.replacingOccurrences(of: "\r", with: "")
    var checksum = Data(Insecure.MD5.hash(data: Data(normalized.utf8))).base64EncodedString().replacingOccurrences(of: "=", with: "")
    if !validChecksum { checksum = "AAAA" + checksum.dropFirst(4) }
    return "! Checksum: \(checksum)\r\n" + body
}

private func makeStore(snapshot: [Int: String] = [:]) throws -> FilterStore {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let snapshotDirectory = root.appendingPathComponent("snapshot", isDirectory: true)
    try FileManager.default.createDirectory(at: snapshotDirectory, withIntermediateDirectories: true)
    for (id, text) in snapshot {
        try text.write(to: snapshotDirectory.appendingPathComponent("\(id).txt"), atomically: true, encoding: .utf8)
    }
    return FilterStore(container: SharedContainer(rootURL: root), snapshotDirectory: snapshotDirectory)
}

private final class FakeFetcher: HTTPFetching, @unchecked Sendable {
    enum Response { case data(String, etag: String?), notModified, failure }
    private let lock = NSLock()
    private var responses: [String: Response] = [:]
    private(set) var requests: [(url: String, etag: String?)] = []

    func set(_ response: Response, for url: URL) {
        lock.withLock { responses[url.absoluteString] = response }
    }

    func fetch(_ url: URL, etag: String?) async throws -> FetchResult {
        let response = lock.withLock {
            requests.append((url.absoluteString, etag))
            return responses[url.absoluteString] ?? .failure
        }
        switch response {
        case .data(let text, let etag): return .data(Data(text.utf8), etag: etag)
        case .notModified: return .notModified
        case .failure: throw URLError(.cannotConnectToHost)
        }
    }
}

private final class Clock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
}

private let primary = FilterSource(name: "primary", filtersBaseURL: URL(string: "https://primary.example/filters")!)
private let mirror = FilterSource(name: "mirror", filtersBaseURL: URL(string: "https://mirror.example/filters")!)

@Suite struct FilterListHeaderTests {
    @Test func parsesHeader() {
        let header = FilterListHeader(text: "! Checksum: abc\r\n! Title: AdGuard Base filter (Optimized)\r\n! Version: 2.5.7.97\r\n! Expires: 5 days (update frequency)\r\n||a.example^\r\n! Version: 9\r\n")
        #expect(header.title == "AdGuard Base filter (Optimized)")
        #expect(header.version == "2.5.7.97")
        #expect(header.expires == TimeInterval(5 * 86400))
        #expect(header.checksum == "abc")
    }

    @Test func parsesExpiresUnits() {
        #expect(FilterListHeader.parseExpires("12 hours") == TimeInterval(12 * 3600))
        #expect(FilterListHeader.parseExpires("1 day") == TimeInterval(86400))
        #expect(FilterListHeader.parseExpires("4") == TimeInterval(4 * 86400))
        #expect(FilterListHeader.parseExpires("soon") == nil)
        #expect(FilterListHeader.parseExpires("0 days") == nil)
    }

    @Test func validatesChecksum() {
        #expect(FilterListHeader.checksumIsValid(makeList()) == true)
        #expect(FilterListHeader.checksumIsValid(makeList(validChecksum: false)) == false)
        #expect(FilterListHeader.checksumIsValid(makeList() + "||tampered.example^\r\n") == false)
        #expect(FilterListHeader.checksumIsValid("! Title: x\n||a.example^\n") == nil)
    }
}

@Suite struct FilterStoreTests {
    @Test func prefersDownloadedCopyOverSnapshot() throws {
        let store = try makeStore(snapshot: [2: "snapshot", 3: "snapshot3"])
        #expect(store.text(for: 2) == "snapshot")
        try store.install("downloaded", for: 2)
        #expect(store.text(for: 2) == "downloaded")
        #expect(store.text(for: 3) == "snapshot3")
        #expect(store.text(for: 99) == nil)
    }

    @Test func indexRoundTrip() throws {
        let store = try makeStore()
        #expect(store.loadIndex() == FilterIndex())
        var index = FilterIndex()
        index.lastCheck = Date(timeIntervalSince1970: 1000)
        index.entries[2] = FilterIndexEntry(version: "1", etag: "e", source: "s", fetchedAt: Date(timeIntervalSince1970: 500), expires: 60)
        try store.save(index)
        #expect(store.loadIndex() == index)
    }
}

@Suite struct FilterUpdaterTests {
    private func makeUpdater(_ store: FilterStore, _ fetcher: FakeFetcher, _ clock: Clock) -> FilterUpdater {
        FilterUpdater(store: store, sources: [primary, mirror], fetcher: fetcher, now: { clock.date })
    }

    @Test func downloadsAndRecordsMetadata() async throws {
        let store = try makeStore()
        let fetcher = FakeFetcher()
        let clock = Clock()
        fetcher.set(.data(makeList(version: "2.0", expires: "12 hours"), etag: "\"v2\""), for: primary.url(for: 2)!)
        let report = await makeUpdater(store, fetcher, clock).update(ids: [2])
        #expect(report.updated == [2])
        #expect(store.text(for: 2)?.contains("! Version: 2.0") == true)
        let entry = store.loadIndex().entries[2]
        #expect(entry?.version == "2.0")
        #expect(entry?.etag == "\"v2\"")
        #expect(entry?.source == "primary")
        #expect(entry?.expires == TimeInterval(12 * 3600))
        #expect(store.loadIndex().lastCheck == clock.date)
    }

    @Test func fallsBackToTheNextSource() async throws {
        let store = try makeStore()
        let fetcher = FakeFetcher()
        fetcher.set(.data(makeList(), etag: nil), for: mirror.url(for: 2)!)
        let report = await makeUpdater(store, fetcher, Clock()).update(ids: [2])
        #expect(report.updated == [2])
        #expect(store.loadIndex().entries[2]?.source == "mirror")
        #expect(fetcher.requests.map(\.url) == [primary.url(for: 2)!.absoluteString, mirror.url(for: 2)!.absoluteString])
    }

    @Test func rejectsBadChecksumAndBlockPages() async throws {
        let store = try makeStore(snapshot: [2: "snapshot"])
        let fetcher = FakeFetcher()
        fetcher.set(.data(makeList(validChecksum: false), etag: nil), for: primary.url(for: 2)!)
        fetcher.set(.data("<html><body>Access blocked</body></html>", etag: nil), for: mirror.url(for: 2)!)
        let report = await makeUpdater(store, fetcher, Clock()).update(ids: [2])
        #expect(report.failed == [2])
        #expect(store.text(for: 2) == "snapshot")
        #expect(store.loadIndex().entries[2] == nil)
    }

    @Test func neverChecksMoreOftenThanEverySixHours() async throws {
        let store = try makeStore()
        let fetcher = FakeFetcher()
        let clock = Clock()
        fetcher.set(.data(makeList(expires: "1 hours"), etag: "\"a\""), for: primary.url(for: 2)!)
        let updater = makeUpdater(store, fetcher, clock)
        #expect(await updater.update(ids: [2]).updated == [2])

        clock.date += 5 * 3600 // list expired after 1 hour, but the last check was 5 hours ago
        let tooSoon = await updater.update(ids: [2])
        #expect(tooSoon.skippedTooSoon)
        #expect(fetcher.requests.count == 1)

        clock.date += 3600 + 1
        fetcher.set(.notModified, for: primary.url(for: 2)!)
        let later = await updater.update(ids: [2])
        #expect(!later.skippedTooSoon)
        #expect(later.unchanged == [2])
        #expect(fetcher.requests.last?.etag == "\"a\"")
    }

    @Test func skipsListsThatAreStillFresh() async throws {
        let store = try makeStore()
        let fetcher = FakeFetcher()
        let clock = Clock()
        fetcher.set(.data(makeList(expires: "5 days"), etag: nil), for: primary.url(for: 2)!)
        let updater = makeUpdater(store, fetcher, clock)
        _ = await updater.update(ids: [2])
        clock.date += 24 * 3600
        let report = await updater.update(ids: [2])
        #expect(report.unchanged == [2])
        #expect(fetcher.requests.count == 1)
        #expect(updater.dueLists(among: [2, 3]) == [3])
        clock.date += 5 * 24 * 3600
        #expect(updater.dueLists(among: [2, 3]) == [2, 3])
    }

    @Test func forceIgnoresTheWaitButUsesETags() async throws {
        let store = try makeStore()
        let fetcher = FakeFetcher()
        let clock = Clock()
        fetcher.set(.data(makeList(), etag: "\"a\""), for: primary.url(for: 2)!)
        let updater = makeUpdater(store, fetcher, clock)
        _ = await updater.update(ids: [2])
        clock.date += 60
        fetcher.set(.notModified, for: primary.url(for: 2)!)
        let report = await updater.update(ids: [2], force: true)
        #expect(report.unchanged == [2])
        #expect(fetcher.requests.count == 2)
        #expect(fetcher.requests.last?.etag == "\"a\"")
        #expect(store.loadIndex().entries[2]?.fetchedAt == clock.date)
    }

    @Test func doesNotSendAnETagFromAnotherSource() async throws {
        let store = try makeStore()
        let fetcher = FakeFetcher()
        let clock = Clock()
        fetcher.set(.data(makeList(), etag: "\"mirror-tag\""), for: mirror.url(for: 2)!)
        let updater = makeUpdater(store, fetcher, clock)
        _ = await updater.update(ids: [2])
        clock.date += 10 * 24 * 3600
        _ = await updater.update(ids: [2])
        let second = fetcher.requests.suffix(2)
        #expect(second.first?.etag == nil)             // primary: tag belongs to the mirror
        #expect(second.last?.etag == "\"mirror-tag\"") // mirror
    }

    @Test func aFreshSnapshotIsNotDownloadedAgain() async throws {
        let clock = Clock()
        let base = try makeStore(snapshot: [2: "snapshot"])
        let store = FilterStore(container: base.container, snapshotDirectory: base.snapshotDirectory, snapshotDate: clock.date.addingTimeInterval(-86400))
        let fetcher = FakeFetcher()
        fetcher.set(.data(makeList(), etag: nil), for: primary.url(for: 2)!)
        fetcher.set(.data(makeList(), etag: nil), for: primary.url(for: 3)!)
        let updater = makeUpdater(store, fetcher, clock)
        // List 2 is in the one-day-old snapshot; list 3 is not bundled at all.
        let report = await updater.update(ids: [2, 3])
        #expect(report.unchanged == [2])
        #expect(report.updated == [3])
        clock.date += 5 * 86400
        #expect(updater.dueLists(among: [2]) == [2])
    }

    @Test func theDNSBlocklistComesFromItsOwnAddress() async throws {
        let store = try makeStore()
        let fetcher = FakeFetcher()
        let github = FilterSource(name: "github", filtersBaseURL: URL(string: "https://raw.example/filters")!)
        #expect(github.url(for: DNSFilter.id) == DNSFilter.downloadURL)
        #expect(mirror.url(for: DNSFilter.id) == nil)
        fetcher.set(.data("! Title: AdGuard DNS filter\n||ads.example^\n", etag: nil), for: DNSFilter.downloadURL)
        let updater = FilterUpdater(store: store, sources: [github, mirror], fetcher: fetcher, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        let report = await updater.update(ids: [DNSFilter.id])
        #expect(report.updated == [DNSFilter.id])
        #expect(store.text(for: DNSFilter.id)?.contains("||ads.example^") == true)
        #expect(fetcher.requests.map(\.url) == [DNSFilter.downloadURL.absoluteString])
    }

    @Test func aFailedCheckStillCountsForTheSixHourRule() async throws {
        let store = try makeStore()
        let fetcher = FakeFetcher()
        let clock = Clock()
        let updater = makeUpdater(store, fetcher, clock)
        #expect(await updater.update(ids: [2]).failed == [2])
        clock.date += 3600
        #expect(await updater.update(ids: [2]).skippedTooSoon)
    }
}

@Suite struct RealListTests {
    /// Runs against the bundled snapshot when it has been fetched (scripts/update-snapshot.sh).
    @Test func checksumMatchesRealLists() throws {
        let snapshot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Snapshot/ios", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: snapshot, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "txt" {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(FilterListHeader.checksumIsValid(text) == true, "checksum of \(file.lastPathComponent)")
            #expect(FilterListHeader(text: text).version != nil)
        }
    }
}
