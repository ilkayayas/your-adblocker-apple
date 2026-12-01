import Core
import FilterEngine
import Foundation

/// Answers the messages the Safari Web Extension's background page sends to its
/// native handler. Kept free of extension APIs so that it can be unit-tested.
public final class WebExtensionMessageProcessor: @unchecked Sendable {
    public let container: SharedContainer
    private let appVersion: String
    private let lock = NSLock()
    private var engine: WebExtension?

    private let reportEmail: String

    /// - Parameter reportEmail: recipient of "Report an ad" e-mails; empty leaves
    ///   the recipient for the user to fill in.
    public init(container: SharedContainer, appVersion: String, reportEmail: String = "") {
        self.container = container
        self.appVersion = appVersion
        self.reportEmail = reportEmail
    }

    /// - Returns: the reply, and the blockers Safari must reload afterwards.
    /// - Parameter now: injected for tests.
    public func handle(_ message: [String: Any], now: Date = Date()) -> (reply: [String: Any], reload: [BlockerKind]) {
        let entitled = container.isEntitled(at: now)
        // Protection counts as off while nothing is paid for.
        let settings = container.effectiveSettings(at: now)

        // The trial may have ended while the app was not running. This handler
        // runs on every page load, so it is the first to notice: take the rules
        // away from Safari now.
        var reload: [BlockerKind] = []
        if !entitled, container.rulesAreActive, (try? BlockerRules.deactivateAll(in: container)) != nil {
            reload = BlockerKind.allCases
        }

        switch message["type"] as? String {
        case "lookup":
            return (lookup(message, settings: settings), reload)
        case "siteState":
            var reply = siteState(message, settings: settings)
            reply["entitled"] = entitled
            return (reply, reload)
        case "setSiteAllowed":
            guard entitled else { return (["ok": false], reload) }
            return setSiteAllowed(message, settings: settings)
        default:
            return (["error": "unknown message"], reload)
        }
    }

    // MARK: - Advanced rules

    /// Rules Safari cannot apply natively (scriptlets, extended CSS, injected
    /// CSS and scripts) for one frame. Empty when protection is off or the site
    /// is allowed.
    private func lookup(_ message: [String: Any], settings: UserSettings) -> [String: Any] {
        guard settings.protectionEnabled,
              let urlText = message["url"] as? String, let url = URL(string: urlText)
        else { return [:] }
        let topURL = (message["topUrl"] as? String).flatMap(URL.init(string:))
        // What counts for "allowed" is the site in the address bar.
        if let siteHost = (topURL ?? url).host, settings.allows(host: siteHost) {
            return [:]
        }
        var reply: [String: Any] = [:]
        // The YouTube module runs in the top frame of YouTube pages.
        if topURL == nil, let host = url.host, settings.youtube.enabled, settings.isYouTube(host: host) {
            reply["youtube"] = youtubeConfiguration(settings, enabled: true)
        }
        if let configuration = webExtension()?.lookup(pageUrl: url, topUrl: topURL) {
            reply["payload"] = [
                "css": configuration.css,
                "extendedCss": configuration.extendedCss,
                "js": configuration.js,
                "scriptlets": configuration.scriptlets.map { ["name": $0.name, "args": $0.args] as [String: Any] },
                "engineTimestamp": configuration.engineTimestamp,
            ] as [String: Any]
        }
        return reply
    }

    private func youtubeConfiguration(_ settings: UserSettings, enabled: Bool) -> [String: Any] {
        [
            "enabled": enabled,
            "speed": settings.youtube.speed,
            "mute": settings.youtube.mute,
            "autoSkip": settings.youtube.autoSkip,
        ]
    }

    private func webExtension() -> WebExtension? {
        lock.withLock {
            if engine == nil {
                engine = try? WebExtension(containerURL: AdvancedRulesEngine.directory(in: container))
            }
            return engine
        }
    }

    // MARK: - Popup and YouTube

    private func siteState(_ message: [String: Any], settings: UserSettings) -> [String: Any] {
        let host = (message["url"] as? String).flatMap(Self.pageHost)
        var reply: [String: Any] = [
            "protectionEnabled": settings.protectionEnabled,
            "appVersion": appVersion,
            "reportEmail": reportEmail,
            "lists": settings.enabledFilters(preferredLanguages: Locale.preferredLanguages).map(\.id),
        ]
        if let host {
            reply["host"] = host
            reply["allowed"] = settings.allows(host: host)
            let youtubeActive = settings.protectionEnabled && settings.youtube.enabled
                && settings.isYouTube(host: host) && !settings.allows(host: host)
            reply["youtube"] = youtubeConfiguration(settings, enabled: youtubeActive)
        }
        return reply
    }

    private func setSiteAllowed(_ message: [String: Any], settings: UserSettings) -> (reply: [String: Any], reload: [BlockerKind]) {
        guard let host = (message["url"] as? String).flatMap(Self.pageHost),
              let allowed = message["allowed"] as? Bool
        else { return (["ok": false], []) }
        var updated = settings
        // Remove the host and any entry that covers it, then add it back if asked.
        updated.allowlist.removeAll { host == $0 || host.hasSuffix("." + $0) }
        if allowed {
            updated.allowlist.append(host)
            updated.allowlist.sort()
        }
        guard updated != settings else {
            return (["ok": true, "allowed": allowed, "host": host], [])
        }
        do {
            try container.save(updated)
            try BlockerRules.composeAll(settings: updated, in: container)
        } catch {
            return (["ok": false], [])
        }
        return (["ok": true, "allowed": allowed, "host": host], BlockerKind.allCases)
    }

    /// Host of a page for the allowed-sites list: lower case, without `www.`.
    static func pageHost(_ urlText: String) -> String? {
        guard let url = URL(string: urlText), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else { return nil }
        return UserSettings.normalizedHost(urlText)
    }
}
