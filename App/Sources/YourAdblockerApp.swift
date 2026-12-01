#if os(iOS)
import BackgroundTasks
#endif
import Core
import SafariServices
import SwiftUI

@main
struct YourAdblockerApp: App {
    @State private var engine = ProtectionEngine()
    @State private var safari = SafariState()
    @State private var store = Store()
    @State private var dns = DNSController()

    /// Progress of the automation hooks, to see where a run waits.
    private func trace(_ step: String) {
        if ProcessInfo.processInfo.arguments.contains("-printStatusAndExit") {
            print("HOOK \(step)")
        }
    }

    private func waitUntilIdle() async {
        try? await Task.sleep(for: .milliseconds(500))
        while engine.isBusy {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(engine)
                .environment(safari)
                .environment(store)
                .environment(dns)
                .task {
                    let arguments = ProcessInfo.processInfo.arguments
                    // Automation hooks used by UI tests and command-line runs.
                    if let index = arguments.firstIndex(of: "-openExtensionSettings"),
                       let kind = arguments.dropFirst(index + 1).first.flatMap(BlockerKind.init(rawValue:)) {
                        // The system only honours the request once the app is active.
                        var opened = false
                        for _ in 0..<10 where !opened {
                            try? await Task.sleep(for: .milliseconds(700))
                            opened = await SafariSettings.open(for: [kind])
                        }
                        print("OPEN-SETTINGS \(kind.rawValue) \(opened)")
                        return
                    }
                    #if DEBUG
                    if let index = arguments.firstIndex(of: "-grantEntitlement"),
                       let value = arguments.dropFirst(index + 1).first {
                        DebugEntitlement.store(value)
                    }
                    #endif
                    engine.onSettingsSaved = { await dns.sync(settings: $0) }
                    engine.onDNSFilterUpdated = { await dns.sync(settings: engine.settings) }
                    store.onChange = {
                        await engine.rebuild()
                        await dns.sync(settings: engine.settings)
                    }
                    trace("store")
                    await store.start()
                    trace("store done")
                    #if os(iOS)
                    BackgroundRefresh.schedule()
                    #else
                    BackgroundRefresh.start(engine: engine)
                    #endif
                    trace("engine")
                    await engine.start()
                    trace("engine done")
                    // The root view also starts the engine when the scene becomes
                    // active; let that finish so the hooks below are not coalesced away.
                    await waitUntilIdle()
                    if let index = arguments.firstIndex(of: "-setProtection"),
                       let value = arguments.dropFirst(index + 1).first {
                        await engine.update { $0.protectionEnabled = (value == "on") }
                    }
                    if arguments.contains("-resetSettings") {
                        await engine.update { $0 = UserSettings() }
                        await waitUntilIdle()
                    }
                    if arguments.contains("-defaultCategories") {
                        await engine.update { $0.enabledCategories = FilterCategory.defaultEnabled }
                    }
                    // Test-only settings: extra rules ("|||"-separated) and a host
                    // that is treated like YouTube. "none" clears them.
                    if let index = arguments.firstIndex(of: "-testRules"),
                       let value = arguments.dropFirst(index + 1).first {
                        let rules = value == "none" ? [] : value.components(separatedBy: "|||")
                        await engine.update { $0.testRules = rules }
                    }
                    if let index = arguments.firstIndex(of: "-testYouTubeHost"),
                       let value = arguments.dropFirst(index + 1).first {
                        await engine.update { $0.testYouTubeHosts = value == "none" ? [] : [value] }
                    }
                    if let index = arguments.firstIndex(of: "-setAllowlist"),
                       let value = arguments.dropFirst(index + 1).first {
                        let hosts = value == "none" ? [] : value.split(separator: ",").compactMap { UserSettings.normalizedHost(String($0)) }
                        await engine.update { $0.allowlist = hosts }
                    }
                    // DNS protection: `-setDNS off|native` and a probe that resolves an
                    // ad domain and a neutral one through the system resolver.
                    if let index = arguments.firstIndex(of: "-setDNS"),
                       let value = arguments.dropFirst(index + 1).first {
                        await engine.update {
                            $0.dns.enabled = value != "off"
                            if let mode = DNSProtection.Mode(rawValue: value) { $0.dns.mode = mode }
                        }
                    }
                    trace("dns")
                    await dns.sync(settings: engine.settings)
                    trace("dns done")
                    if arguments.contains("-dnsProbe") {
                        print("DNS-SETTINGS enabled=\(engine.settings.dns.enabled) mode=\(engine.settings.dns.mode) url=\(engine.settings.dns.nativeServerURL?.absoluteString ?? "nil") entitled=\(SharedContainer.appGroup()?.isEntitled() ?? false)")
                        // Give the tunnel a moment to connect before probing.
                        for _ in 0..<20 where dns.lastError == nil && (dns.status == .starting || dns.status == .needsApproval) {
                            try? await Task.sleep(for: .milliseconds(500))
                            await dns.refreshStatus()
                        }
                        print("DNS-STATUS \(dns.status) error=\(dns.lastError ?? "none")")
                        #if DNS_TUNNEL_ENABLED
                        print("DNS-SYSTEM \(await TunnelManager.diagnostics())")
                        #endif
                        if let report = SharedContainer.appGroup()?.loadTunnelReport() {
                            let megabytes = report.memoryFootprint.map { String(format: "%.1f MB", Double($0) / 1_048_576) } ?? "?"
                            print("DNS-TUNNEL \(report.state) \(report.message ?? "") memory=\(megabytes) interface=\(report.interface ?? "?") at \(report.date)")
                        }
                        if let counters = SharedContainer.appGroup()?.loadDNSCounters().day(Date()) {
                            print("DNS-COUNTERS today total=\(counters.total) blocked=\(counters.blocked)")
                        }
                        if arguments.contains("-dnsLoad") {
                            // Some real traffic for the memory and counter readings.
                            let hosts = ["apple.com", "google.com", "wikipedia.org", "github.com", "bbc.com", "ntv.com.tr", "hurriyet.com.tr",
                                         "eksisozluk.com", "youtube.com", "cloudflare.com", "microsoft.com", "amazon.com", "mozilla.org",
                                         "googlesyndication.com", "google-analytics.com", "adnxs.com", "criteo.com", "taboola.com",
                                         "scorecardresearch.com", "googletagmanager.com", "ads.yahoo.com", "adservice.google.com"]
                            var blocked = 0
                            for round in 0..<12 {
                                for host in hosts where DNSProbe.resolve("r\(round)-\(host)".replacingOccurrences(of: "r\(round)-", with: round == 0 ? "" : "www.")).hasPrefix("no address") {
                                    blocked += 1
                                }
                            }
                            print("DNS-LOAD resolved \(hosts.count * 12) names, \(blocked) without an address")
                            try? await Task.sleep(for: .seconds(24))
                            if let report = SharedContainer.appGroup()?.loadTunnelReport() {
                                let megabytes = report.memoryFootprint.map { String(format: "%.1f MB", Double($0) / 1_048_576) } ?? "?"
                                print("DNS-TUNNEL-AFTER-LOAD \(report.state) memory=\(megabytes) at \(report.date)")
                            }
                            if let counters = SharedContainer.appGroup()?.loadDNSCounters().day(Date()) {
                                print("DNS-COUNTERS-AFTER-LOAD total=\(counters.total) blocked=\(counters.blocked)")
                            }
                        }
                        // Extra names for the probe, to get past the system's DNS cache.
                        var probeHosts = ["doubleclick.net", "example.org"]
                        if let index = arguments.firstIndex(of: "-probeHosts"), let value = arguments.dropFirst(index + 1).first {
                            probeHosts = value.split(separator: ",").map(String.init)
                        }
                        for host in probeHosts {
                            print("DNS-PROBE \(host) \(DNSProbe.resolve(host))")
                        }
                    }
                    if arguments.contains("-rebuild") {
                        await engine.rebuild()
                    }
                    // Runs what the background wake-ups run, one step per wake-up,
                    // as if a download had just brought changed lists.
                    if arguments.contains("-backgroundSteps"), let container = SharedContainer.appGroup() {
                        await waitUntilIdle()
                        container.save(.convert)
                        for step in 1...4 {
                            let before = container.loadUpdateStage()
                            let start = Date()
                            let finished = await engine.runBackgroundStep()
                            print("BACKGROUND-STEP \(step) stage=\(before.rawValue) seconds=\(String(format: "%.1f", Date().timeIntervalSince(start))) finished=\(finished)")
                            if finished { break }
                        }
                    }
                    #if os(iOS)
                    if let index = arguments.firstIndex(of: "-openURL"),
                       let url = arguments.dropFirst(index + 1).first.flatMap(URL.init(string:)) {
                        await UIApplication.shared.open(url)
                        return
                    }
                    #endif
                    await waitUntilIdle()
                    if arguments.contains("-printStatusAndExit") {
                        if let data = try? JSONEncoder().encode(engine.settings) {
                            print("SETTINGS-JSON " + String(decoding: data, as: UTF8.self))
                        }
                        print("LAST-ERROR \(engine.lastError ?? "none")")
                        if let status = engine.status, let data = try? JSONEncoder().encode(status) {
                            print("STATUS-JSON " + String(decoding: data, as: UTF8.self))
                        }
                        for kind in BlockerKind.allCases {
                            let id = kind.extensionBundleID(appBundleID: Bundle.main.bundleIdentifier ?? "")
                            let state = try? await SFContentBlockerManager.stateOfContentBlocker(withIdentifier: id)
                            print("BLOCKER-ENABLED \(kind.rawValue) \(state?.isEnabled ?? false)")
                        }
                        #if os(iOS)
                        let pending = await BGTaskScheduler.shared.pendingTaskRequests()
                        let earliest = pending.first?.earliestBeginDate.map { "\(Int($0.timeIntervalSinceNow / 60)) min" } ?? "-"
                        print("BACKGROUND-REQUEST pending=\(pending.count) earliest in \(earliest) refreshStatus=\(UIApplication.shared.backgroundRefreshStatus.rawValue)")
                        #endif
                        await safari.refresh()
                        print("WEB-EXTENSION-ENABLED \(safari.webExtensionEnabled.map(String.init) ?? "unknown")")
                        exit(0)
                    }
                }
        }
        #if os(macOS)
        .defaultSize(width: 520, height: 760)
        #endif
        #if os(iOS)
        .backgroundTask(.appRefresh(BackgroundRefresh.taskIdentifier)) {
            let start = Date()
            let finished = await engine.runBackgroundStep()
            BackgroundRefresh.log.info("wake-up took \(Date().timeIntervalSince(start), format: .fixed(precision: 1)) s, finished: \(finished)")
            BackgroundRefresh.schedule(soon: !finished)
        }
        #endif
    }
}
