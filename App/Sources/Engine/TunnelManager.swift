#if DNS_TUNNEL_ENABLED
import Core
import Foundation
@preconcurrency import NetworkExtension

/// Installs and controls the DNS-only packet tunnel ("Local filtering"). This
/// file is compiled only when the tunnel is part of the build.
@MainActor
enum TunnelManager {
    static var tunnelBundleID: String { (Bundle.main.bundleIdentifier ?? "") + ".Tunnel" }

    private static func load() async throws -> NETunnelProviderManager? {
        let managers = try await NETunnelProviderManager.loadAllFromPreferences()
        // More than one would be a leftover; keep the first, remove the rest.
        for extra in managers.dropFirst() {
            try? await extra.removeFromPreferences()
        }
        return managers.first
    }

    /// Installs or updates the configuration and starts the tunnel.
    static func enable(wifiExceptions: [String]) async throws -> NEVPNStatus {
        let manager = try await load() ?? NETunnelProviderManager()
        let proto = (manager.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
        proto.providerBundleIdentifier = tunnelBundleID
        // Shown in Settings; there is no remote server.
        proto.serverAddress = "On this device"
        manager.protocolConfiguration = proto
        manager.localizedDescription = "Your Adblocker"
        // On-demand keeps the tunnel up and brings it back after a restart.
        manager.onDemandRules = DNSController.onDemandRules(wifiExceptions: wifiExceptions)
        manager.isOnDemandEnabled = true
        manager.isEnabled = true
        try await manager.saveToPreferences()
        // The system only accepts a start after the saved configuration is loaded again.
        try await manager.loadFromPreferences()
        if manager.connection.status != .connected, manager.connection.status != .connecting {
            try manager.connection.startVPNTunnel()
        }
        return manager.connection.status
    }

    static func disable() async throws {
        guard let manager = try await load() else { return }
        manager.isOnDemandEnabled = false
        try? await manager.saveToPreferences()
        manager.connection.stopVPNTunnel()
        try await manager.removeFromPreferences()
    }

    static func status() async -> NEVPNStatus? {
        (try? await load())?.connection.status
    }

    /// One line about the system's view of the tunnel, for diagnostics.
    static func diagnostics() async -> String {
        guard let manager = try? await load() else { return "no configuration" }
        let lastError: String = await withCheckedContinuation { continuation in
            manager.connection.fetchLastDisconnectError { error in
                continuation.resume(returning: error.map { "\($0)" } ?? "none")
            }
        }
        let provider = (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier ?? "?"
        return "status=\(manager.connection.status.rawValue) enabled=\(manager.isEnabled) onDemand=\(manager.isOnDemandEnabled) provider=\(provider) lastDisconnect=\(lastError)"
    }

    /// Tells a running tunnel to load the blocklist and the allowed sites again.
    static func reload() async {
        guard let session = (try? await load())?.connection as? NETunnelProviderSession,
              session.status == .connected
        else { return }
        try? session.sendProviderMessage(Data("reload".utf8)) { _ in }
    }
}
#endif
