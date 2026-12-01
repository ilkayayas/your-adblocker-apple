import Conversion
import Core
import Foundation
import Observation

/// Drives Safari protection: builds the rule files from the filter lists and the
/// user's settings, reloads the blockers and updates the lists. Heavy work runs
/// off the main actor; this object only publishes state for the UI.
///
/// Work is staged (see `UpdateStage`): each stage is persisted before it runs, so
/// an interrupted run continues at the next launch or background wake-up.
@MainActor
@Observable
final class ProtectionEngine {
    enum Activity: Equatable {
        case idle
        case updatingLists
        case converting
        case reloading
    }

    private(set) var settings: UserSettings
    private(set) var status: ProtectionStatus?
    private(set) var activity = Activity.idle
    private(set) var lastError: String?
    private(set) var lastUpdateReport: FilterUpdater.Report?
    /// Last time the lists were checked for updates.
    private(set) var lastUpdateCheck: Date?

    let container: SharedContainer?
    private let store: FilterStore?
    private let appBundleID = Bundle.main.bundleIdentifier ?? ""
    private var rebuildRequested = false

    init(container: SharedContainer? = .appGroup()) {
        self.container = container
        settings = container?.loadSettings() ?? UserSettings()
        status = container?.loadStatus()
        #if os(macOS)
        let snapshot = Bundle.main.url(forResource: "macos", withExtension: nil)
        #else
        let snapshot = Bundle.main.url(forResource: "ios", withExtension: nil)
        #endif
        let snapshotDate = FilterStore.snapshotDate(manifestURL: Bundle.main.url(forResource: "manifest", withExtension: "json"))
        store = container.map { FilterStore(container: $0, snapshotDirectory: snapshot, snapshotDate: snapshotDate) }
        lastUpdateCheck = store?.loadIndex().lastCheck
    }

    var preferredLanguages: [String] { Locale.preferredLanguages }
    /// True while work is running or queued.
    var isBusy: Bool { activity != .idle || rebuildRequested }
    var enabledFilterIDs: [Int] { settings.enabledFilters(preferredLanguages: preferredLanguages).map(\.id) }

    /// Called after settings were saved, so that DNS protection can follow them.
    var onSettingsSaved: (@MainActor (UserSettings) async -> Void)?
    /// Called after the DNS blocklist was downloaded.
    var onDNSFilterUpdated: (@MainActor () async -> Void)?

    /// Called when the app comes to the foreground: builds the rules on first
    /// launch, finishes interrupted work and checks for list updates (at most
    /// every 6 hours).
    func start() async {
        if status == nil {
            container?.save(.convert)
        }
        // A trial that ended (or a purchase made elsewhere) changes what Safari
        // should have, even though no setting changed.
        if let container, container.rulesAreActive != container.effectiveSettings().protectionEnabled {
            container.save(.convert)
        }
        await runPendingStages()
        await updateLists(force: false)
    }

    /// Saves changed settings and rebuilds the rules.
    func update(_ change: (inout UserSettings) -> Void) async {
        var copy = settings
        change(&copy)
        guard copy != settings else { return }
        let previous = settings
        settings = copy
        do {
            try container?.save(copy)
        } catch {
            lastError = error.localizedDescription
        }
        // The web extension reads these from the saved settings; no rules change.
        var comparable = copy
        comparable.youtube = previous.youtube
        comparable.testYouTubeHosts = previous.testYouTubeHosts
        comparable.dns = previous.dns
        await onSettingsSaved?(copy)
        if comparable == previous { return }
        await rebuild()
    }

    /// Converts the lists and reloads the blockers. A call made while a run is in
    /// progress leads to one more run with the latest settings.
    func rebuild() async {
        container?.save(.convert)
        guard activity == .idle else {
            rebuildRequested = true
            return
        }
        await runPendingStages()
    }

    /// Downloads lists that are due and rebuilds when something changed.
    /// - Parameter force: an explicit "Update now"; skips the 6-hour wait.
    func updateLists(force: Bool) async {
        guard activity == .idle, await downloadLists(force: force) else { return }
        await runPendingStages()
    }

    /// One short unit of work for a background wake-up: either the download or
    /// the next pending stage. Returns true when nothing is left to do.
    func runBackgroundStep() async -> Bool {
        guard let container, activity == .idle else { return true }
        switch container.loadUpdateStage() {
        case .idle:
            return await !downloadLists(force: false)
        case .convert:
            await convertStage()
            return false
        case .reload:
            await reloadStage()
            return true
        }
    }

    // MARK: - Stages

    private func runPendingStages() async {
        guard let container, activity == .idle else { return }
        repeat {
            rebuildRequested = false
            if container.loadUpdateStage() == .convert {
                await convertStage()
            }
            if container.loadUpdateStage() == .reload {
                await reloadStage()
            }
        } while rebuildRequested
    }

    /// Returns true when at least one list changed (the stage is then `.convert`).
    private func downloadLists(force: Bool) async -> Bool {
        guard let store, let container else { return false }
        activity = .updatingLists
        defer { activity = .idle }
        // The DNS blocklist is only fetched while Local filtering uses it.
        let wantsDNSFilter = settings.dns.enabled && settings.dns.mode == .local
        let ids = enabledFilterIDs + (wantsDNSFilter ? [DNSFilter.id] : [])
        let report = await FilterUpdater(store: store).update(ids: ids, force: force)
        lastUpdateReport = report
        lastUpdateCheck = store.loadIndex().lastCheck
        if report.updated.contains(DNSFilter.id) {
            await onDNSFilterUpdated?()
        }
        // Only Safari lists need a conversion.
        guard report.updated.contains(where: { $0 != DNSFilter.id }) else { return false }
        container.save(.convert)
        return true
    }

    private func convertStage() async {
        guard let container, let store else {
            lastError = "The shared container is not available."
            return
        }
        activity = .converting
        defer { activity = .idle }
        // Without a running trial or a purchase, protection counts as off.
        var settings = self.settings
        if !container.isEntitled() {
            settings.protectionEnabled = false
        }
        let languages = preferredLanguages
        let ownList = Bundle.main.url(forResource: "your-adblocker", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        let clock = ContinuousClock()
        let start = clock.now
        let result = await Task.detached(priority: .userInitiated) { () -> Result<ProtectionStatus, Error> in
            Result {
                try RulesBuilder(container: container, store: store, ownListText: ownList)
                    .build(settings: settings, preferredLanguages: languages)
            }
        }.value

        switch result {
        case .success(var built):
            built.conversionSeconds = Self.seconds(clock.now - start)
            try? container.save(built)
            status = built
            lastError = nil
            container.save(.reload)
        case .failure(let error):
            // The stage stays `.convert`; the next launch or wake-up tries again.
            lastError = error.localizedDescription
        }
    }

    private func reloadStage() async {
        guard let container else { return }
        activity = .reloading
        defer { activity = .idle }
        let clock = ContinuousClock()
        let start = clock.now
        let errors = await BlockerReloader.reloadAll(appBundleID: appBundleID)
        if var current = container.loadStatus() {
            for (kind, error) in errors {
                current.blockers[kind]?.reloadError = error
            }
            current.reloadSeconds = Self.seconds(clock.now - start)
            try? container.save(current)
            status = current
        }
        // A blocker Safari rejected is shown in the app; retrying in a loop would not help.
        container.save(.idle)
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}
