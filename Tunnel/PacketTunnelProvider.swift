@preconcurrency import AGDnsProxy
import Core
import Foundation
import Network
@preconcurrency import NetworkExtension
import os

/// DNS-only packet tunnel ("Local filtering").
///
/// The tunnel claims a single private address, announces it as the system's DNS
/// server and routes nothing else: no other traffic enters the tunnel and the
/// device's IP address does not change. DNS requests that arrive are filtered
/// on the device by AdGuard DnsLibs with the blocklist in the shared container;
/// everything that is not blocked goes to the resolvers of the network the
/// device is on.
///
/// The tunnel settings follow AdGuard's DnsLibs sample tunnel and the split
/// mode of AdGuard for iOS (GPL-3.0).
final class PacketTunnelProvider: NEPacketTunnelProvider, @unchecked Sendable {
    private static let log = Logger(subsystem: "YourAdblocker", category: "Tunnel")

    /// Address of the tunnel interface and the fake DNS server inside it.
    /// 198.18.0.0/15 is reserved for benchmarking and never routed on the internet.
    private static let interfaceAddress = "198.18.53.1"
    private static let dnsAddress = "198.18.53.53"
    private static let mtu: Int32 = 1500
    private static let filterListID = 1
    private static let allowlistID = 2

    /// All mutable state is touched on this queue only.
    private let queue = DispatchQueue(label: "YourAdblocker.tunnel")
    private var proxy: AGDnsProxy?
    private let proxyLock = NSLock()
    private var listener: AGDnsTunListener?
    private var monitor: NWPathMonitor?
    private var interfaceName: String?
    private var entitlementTimer: DispatchSourceTimer?
    private var counters = PendingCounters()
    private var container: SharedContainer?
    /// Watches the shared container for changed settings (the allowed sites can
    /// change from the Safari popup while the app is not running).
    private var settingsWatcher: DispatchSourceFileSystemObject?
    /// The allowed-sites rules the running proxy was built with.
    private var appliedAllowlist = ""

    // MARK: - Lifecycle

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        guard let container = SharedContainer.appGroup() else {
            completionHandler(TunnelError.noContainer)
            return
        }
        self.container = container
        // Without a running trial or a purchase the tunnel refuses to start.
        guard container.isEntitled() else {
            Self.log.error("not entitled; refusing to start")
            report("failed", TunnelError.notEntitled.localizedDescription)
            completionHandler(TunnelError.notEntitled)
            return
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        settings.mtu = NSNumber(value: Self.mtu)
        // Split mode: only the DNS address is routed into the tunnel.
        let ipv4 = NEIPv4Settings(addresses: [Self.interfaceAddress], subnetMasks: ["255.255.255.255"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: Self.dnsAddress, subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ipv4
        let dns = NEDNSSettings(servers: [Self.dnsAddress])
        dns.matchDomains = [""] // all domains
        settings.dnsSettings = dns

        let interface = Self.currentPhysicalInterface()
        do {
            try queue.sync { try startProxy(interface: interface) }
        } catch {
            report("failed", "\(error)")
            completionHandler(error)
            return
        }
        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self else { return }
            if let error {
                self.queue.sync {
                    self.stopListener()
                    self.stopProxy()
                }
                self.report("failed", "settings: \(error)")
                completionHandler(error)
                return
            }
            self.report("running")
            self.queue.sync {
                self.startMonitoring()
                self.startEntitlementTimer()
                self.startWatchingSettings()
            }
            // A second report once the blocklist is loaded and requests have run,
            // so the app can show the extension's real memory use.
            self.queue.asyncAfter(deadline: .now() + 20) { [weak self] in
                self?.flushCounters()
                self?.report("running")
            }
            Self.log.info("started; upstream interface \(interface ?? "default", privacy: .public)")
            completionHandler(nil)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        queue.sync {
            monitor?.cancel()
            monitor = nil
            entitlementTimer?.cancel()
            entitlementTimer = nil
            settingsWatcher?.cancel()
            settingsWatcher = nil
            stopListener()
            stopProxy()
            flushCounters()
        }
        Self.log.info("stopped, reason \(reason.rawValue)")
        report("stopped", "reason \(reason.rawValue)")
        completionHandler()
    }

    /// The app asks for a reload after the blocklist or the allowed sites changed.
    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        guard String(decoding: messageData, as: UTF8.self) == "reload" else {
            completionHandler?(nil)
            return
        }
        let ok: Bool = queue.sync {
            stopProxy()
            return (try? startProxy(interface: interfaceName)) != nil
        }
        completionHandler?(Data((ok ? "ok" : "failed").utf8))
    }

    override func sleep(completionHandler: @escaping () -> Void) {
        queue.sync { flushCounters() }
        completionHandler()
    }

    // MARK: - DNS proxy

    private func startProxy(interface: String?) throws {
        guard let container, let config = AGDnsProxyConfig.getDefault() else {
            throw TunnelError.proxyFailed("no configuration")
        }
        interfaceName = interface

        // Upstream: the resolvers of the network the device is on. DnsLibs asks
        // the system resolver scoped to the physical interface, so the request
        // does not loop back into this tunnel.
        let upstream = AGDnsUpstream()
        upstream.id = 1
        upstream.address = interface.map { "system://\($0)" } ?? "system://"
        if let interface {
            upstream.outboundInterfaceName = interface
        }
        config.upstreams = [upstream]

        var filters: [AGDnsFilterParams] = []
        if FileManager.default.fileExists(atPath: container.dnsFilterURL.path) {
            // Loaded from the file, not held in memory.
            let list = AGDnsFilterParams()
            list.id = Self.filterListID
            list.data = container.dnsFilterURL.path
            list.inMemory = false
            filters.append(list)
        }
        let allowlist = container.effectiveSettings().dnsAllowlistRules
        appliedAllowlist = allowlist
        if !allowlist.isEmpty {
            let allowed = AGDnsFilterParams()
            allowed.id = Self.allowlistID
            allowed.data = allowlist
            allowed.inMemory = true
            filters.append(allowed)
        }
        config.filters = filters
        #if os(iOS)
        // The extension's memory is limited; DnsLibs may skip rules beyond this.
        config.filtersMemoryLimitBytes = 8 * 1024 * 1024
        #endif

        let events = AGDnsProxyEvents()
        events.onRequestProcessed = { [weak self] event in
            guard let self, let event else { return }
            let blocked = !(event.rules?.isEmpty ?? true) && !event.whitelist
            self.queue.async { self.count(blocked: blocked) }
        }

        var error: NSError?
        let proxy = AGDnsProxy(config: config, handler: events, error: &error)
        if let error {
            // DnsLibs reports a reached memory limit as an error but still runs
            // with the rules that fitted.
            Self.log.error("proxy start: \(error.localizedDescription, privacy: .public)")
        }
        guard let proxy else {
            throw TunnelError.proxyFailed(error?.localizedDescription ?? "unknown")
        }
        setCurrentProxy(proxy)

        // One listener for the whole life of the tunnel. It reads DNS from the
        // packet flow and asks whichever proxy is current. Creating a second
        // listener on the same flow after a restart left DNS unanswered.
        if listener == nil {
            listener = try AGDnsTunListener(
                tunFd: nil,
                orTunnelFlow: packetFlow,
                mtu: Self.mtu,
                messageHandler: { [weak self] message, reply in
                    guard let proxy = self?.currentProxy() else {
                        reply(nil)
                        return
                    }
                    proxy.handleMessage(message, with: AGDnsMessageInfo()) { answer in
                        reply(answer)
                    }
                }
            )
        }
    }

    /// Stops the proxy; the listener stays so that a new proxy can take over.
    private func stopProxy() {
        let old = currentProxy()
        setCurrentProxy(nil)
        old?.stop()
    }

    private func stopListener() {
        listener?.stop()
        listener = nil
    }

    // The listener calls in from its own thread, so the proxy is behind a lock.
    private func currentProxy() -> AGDnsProxy? {
        proxyLock.withLock { proxy }
    }

    private func setCurrentProxy(_ new: AGDnsProxy?) {
        proxyLock.withLock { proxy = new }
    }

    // MARK: - Network changes

    /// The interface DNS should leave through: Wi-Fi, cellular or Ethernet, never
    /// this tunnel.
    private static func physicalInterface(in path: NWPath) -> String? {
        path.availableInterfaces.first { $0.type == .wifi || $0.type == .cellular || $0.type == .wiredEthernet }?.name
    }

    /// A path monitor reports nothing until it has run, so wait briefly for its
    /// first update.
    private static func currentPhysicalInterface() -> String? {
        let monitor = NWPathMonitor()
        let ready = DispatchSemaphore(value: 0)
        let box = InterfaceBox()
        monitor.pathUpdateHandler = { path in
            box.name = physicalInterface(in: path)
            ready.signal()
        }
        monitor.start(queue: DispatchQueue(label: "YourAdblocker.tunnel.path"))
        _ = ready.wait(timeout: .now() + 3)
        monitor.cancel()
        return box.name
    }

    private final class InterfaceBox: @unchecked Sendable {
        var name: String?
    }

    /// When the device moves to another network the proxy is rebuilt for the new
    /// interface; the tunnel itself stays up.
    private func startMonitoring() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self, path.status == .satisfied else { return }
            let interface = Self.physicalInterface(in: path)
            guard interface != self.interfaceName else { return }
            Self.log.info("network changed to \(interface ?? "none", privacy: .public); restarting the proxy")
            self.reasserting = true
            self.stopProxy()
            do {
                try self.startProxy(interface: interface)
            } catch {
                Self.log.error("restart failed: \(error.localizedDescription, privacy: .public)")
            }
            self.reasserting = false
        }
        monitor.start(queue: queue)
        self.monitor = monitor
    }

    // MARK: - Settings changes

    /// Settings are saved atomically (the file is replaced), so the directory is
    /// watched rather than the file. When the allowed sites differ from what the
    /// proxy was built with, the proxy is rebuilt.
    private func startWatchingSettings() {
        guard let container else { return }
        let descriptor = open(container.rootURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: queue)
        source.setEventHandler { [weak self] in
            guard let self, let container = self.container else { return }
            let allowlist = container.effectiveSettings().dnsAllowlistRules
            guard allowlist != self.appliedAllowlist else { return }
            Self.log.info("allowed sites changed; restarting the proxy")
            self.stopProxy()
            do {
                try self.startProxy(interface: self.interfaceName)
            } catch {
                Self.log.error("restart failed: \(error.localizedDescription, privacy: .public)")
                self.report("failed", "\(error)")
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        settingsWatcher = source
    }

    // MARK: - Entitlement

    /// Stops the tunnel when the trial ends while it is running.
    private func startEntitlementTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 600, repeating: 600)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.flushCounters()
            if let container = self.container, !container.isEntitled() {
                Self.log.info("entitlement ended; stopping")
                self.cancelTunnelWithError(TunnelError.notEntitled)
            }
        }
        timer.resume()
        entitlementTimer = timer
    }

    // MARK: - Diagnostics

    private func report(_ state: String, _ message: String? = nil) {
        container?.save(TunnelReport(
            date: Date(), state: state, message: message,
            memoryFootprint: Self.memoryFootprint(), interface: interfaceName
        ))
    }

    /// Resident memory of this extension, the figure iOS limits.
    private static func memoryFootprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : nil
    }

    // MARK: - Counters

    private struct PendingCounters {
        var total = 0
        var blocked = 0
    }

    private func count(blocked: Bool) {
        counters.total += 1
        if blocked { counters.blocked += 1 }
        // Written in batches to keep disk writes rare.
        if counters.total >= 200 { flushCounters() }
    }

    private func flushCounters() {
        guard let container, counters.total > 0 else { return }
        var stored = container.loadDNSCounters()
        stored.add(total: counters.total, blocked: counters.blocked, on: Date())
        container.save(stored)
        counters = PendingCounters()
        report("running")
    }
}

enum TunnelError: LocalizedError {
    case noContainer
    case notEntitled
    case proxyFailed(String)

    var errorDescription: String? {
        switch self {
        case .noContainer: "The shared container is not available."
        case .notEntitled: "The free trial has ended."
        case .proxyFailed(let reason): "The DNS filter could not start: \(reason)"
        }
    }
}
