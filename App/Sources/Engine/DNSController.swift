import Core
import Foundation
@preconcurrency import NetworkExtension
import Observation

/// Applies the user's DNS protection choice to the system.
///
/// Native mode: `NEDNSSettingsManager` points the system's encrypted DNS at the
/// chosen filtering provider. There is no VPN profile and no tunnel. The system
/// requires the user to select the configuration once in Settings; the app can
/// install, change and remove it but cannot switch it on.
@MainActor
@Observable
final class DNSController {
    enum Status: Equatable {
        /// DNS protection is not installed.
        case off
        /// Installed, but the user has not selected or allowed it yet.
        case needsApproval
        /// The local filter is starting.
        case starting
        case active
        case failed(String)
    }

    private(set) var status = Status.off
    /// The last error from the system, kept for the interface and diagnostics.
    private(set) var lastError: String?
    private var observer: NSObjectProtocol?
    private var tunnelObserver: NSObjectProtocol?
    private var tunnelStatus: NEVPNStatus?
    /// The allowed sites the running tunnel was last told about.
    private var appliedAllowlist: String {
        get { UserDefaults.standard.string(forKey: "dnsAppliedAllowlist") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "dnsAppliedAllowlist") }
    }

    /// Copies the blocklist to where the tunnel reads it: the downloaded copy
    /// when there is one, otherwise the snapshot bundled with the app.
    /// - Returns: true when the tunnel's copy was replaced.
    @discardableResult
    static func prepareFilter() -> Bool {
        guard let container = SharedContainer.appGroup() else { return false }
        let store = FilterStore(container: container, snapshotDirectory: nil)
        let downloaded = store.downloadedURL(for: DNSFilter.id)
        let source = FileManager.default.fileExists(atPath: downloaded.path)
            ? downloaded
            : Bundle.main.url(forResource: "dns", withExtension: "txt")
        guard let source else { return false }
        let target = container.dnsFilterURL
        let sourceDate = (try? source.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let targetDate = (try? target.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let sourceDate, let targetDate, targetDate >= sourceDate { return false }
        try? FileManager.default.createDirectory(at: container.dnsDirectory, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.copyItem(at: source, to: target)
        return true
    }

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: .NEDNSSettingsConfigurationDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refreshStatus() }
        }
        tunnelObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refreshStatus() }
        }
    }

    /// Makes the system match the settings. Without a running trial or a
    /// purchase, DNS protection is removed. The two methods exclude each other.
    func sync(settings: UserSettings, entitled: Bool = SharedContainer.appGroup()?.isEntitled() ?? false) async {
        let wantsLocal = settings.dns.enabled && entitled && settings.dns.mode == .local
        #if DNS_TUNNEL_ENABLED
        do {
            if wantsLocal {
                let filterChanged = Self.prepareFilter()
                let state = try await TunnelManager.enable(wifiExceptions: settings.dns.wifiExceptions)
                // A running tunnel reloads only when what it filters with changed.
                let allowlist = settings.dnsAllowlistRules
                if filterChanged || allowlist != appliedAllowlist {
                    await TunnelManager.reload()
                    appliedAllowlist = allowlist
                }
                tunnelStatus = state
            } else {
                // Nothing to report when cleaning up fails: there is usually
                // nothing installed (and no such service in the simulator).
                try? await TunnelManager.disable()
                tunnelStatus = nil
            }
        } catch {
            lastError = "\(error)"
            status = .failed(error.localizedDescription)
            return
        }
        #endif

        guard settings.dns.enabled, entitled else {
            let manager = NEDNSSettingsManager.shared()
            if (try? await manager.loadFromPreferences()) != nil, manager.dnsSettings != nil {
                try? await manager.removeFromPreferences()
            }
            lastError = nil
            status = .off
            return
        }

        let manager = NEDNSSettingsManager.shared()
        do {
            try await manager.loadFromPreferences()
            let wanted = settings.dns.enabled && entitled && settings.dns.mode == .native
            if wantsLocal {
                if manager.dnsSettings != nil { try await manager.removeFromPreferences() }
                await refreshStatus()
                return
            }
            guard wanted, let url = settings.dns.nativeServerURL else {
                if manager.dnsSettings != nil {
                    try await manager.removeFromPreferences()
                }
                status = .off
                return
            }
            let rules = Self.onDemandRules(wifiExceptions: settings.dns.wifiExceptions)
            if Self.needsUpdate(manager, url: url, rules: rules) {
                // The system resolves the server's own name itself.
                let doh = NEDNSOverHTTPSSettings(servers: [])
                doh.serverURL = url
                manager.dnsSettings = doh
                manager.onDemandRules = rules
                manager.localizedDescription = "Your Adblocker"
                try await manager.saveToPreferences()
                try await manager.loadFromPreferences()
            }
            status = manager.isEnabled ? .active : .needsApproval
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func refreshStatus() async {
        #if DNS_TUNNEL_ENABLED
        if let tunnel = await TunnelManager.status() {
            tunnelStatus = tunnel
            switch tunnel {
            case .connected: status = .active
            case .connecting, .reasserting: status = .starting
            default: status = .needsApproval
            }
            return
        }
        tunnelStatus = nil
        #endif
        let manager = NEDNSSettingsManager.shared()
        guard (try? await manager.loadFromPreferences()) != nil else { return }
        if manager.dnsSettings == nil {
            // Keep a failure visible until the next successful change.
            if case .failed = status { return }
            status = .off
        } else {
            status = manager.isEnabled ? .active : .needsApproval
        }
    }

    private static func needsUpdate(_ manager: NEDNSSettingsManager, url: URL, rules: [NEOnDemandRule]) -> Bool {
        guard let current = manager.dnsSettings as? NEDNSOverHTTPSSettings, current.serverURL == url else { return true }
        let currentExceptions = (manager.onDemandRules ?? []).compactMap { ($0 as? NEOnDemandRuleDisconnect)?.ssidMatch }.flatMap { $0 }
        let wantedExceptions = rules.compactMap { ($0 as? NEOnDemandRuleDisconnect)?.ssidMatch }.flatMap { $0 }
        return currentExceptions != wantedExceptions
    }

    /// Off on the listed Wi-Fi networks, on everywhere else.
    static func onDemandRules(wifiExceptions: [String]) -> [NEOnDemandRule] {
        var rules: [NEOnDemandRule] = []
        if !wifiExceptions.isEmpty {
            let disconnect = NEOnDemandRuleDisconnect()
            disconnect.interfaceTypeMatch = .wiFi
            disconnect.ssidMatch = wifiExceptions
            rules.append(disconnect)
        }
        let connect = NEOnDemandRuleConnect()
        connect.interfaceTypeMatch = .any
        rules.append(connect)
        return rules
    }
}

/// Resolves a host name through the system resolver, for diagnostics.
enum DNSProbe {
    static func resolve(_ host: String) -> String {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        let code = getaddrinfo(host, nil, &hints, &result)
        guard code == 0, let first = result else {
            return "no address (\(String(cString: gai_strerror(code))))"
        }
        defer { freeaddrinfo(result) }
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        getnameinfo(first.pointee.ai_addr, first.pointee.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST)
        return String(cString: buffer)
    }
}
