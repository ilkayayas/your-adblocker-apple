import Foundation

/// Reads and writes the pre-built Safari rule files. Conversion never happens here.
///
/// Every blocker has two files in the shared container:
/// - `<kind>.base.json`: the converted filter rules, written by the app;
/// - `<kind>.json`: the base plus one exception entry per allowed site. This is
///   the file Safari gets. It can be recomposed cheaply, without converting
///   again, when the user allows or disallows a site.
public enum BlockerRules {
    /// A single rule that never matches. Safari rejects an empty array, so this is
    /// what a blocker serves when protection is off or no rules were built yet.
    public static let inertJSON =
        #"[{"trigger":{"url-filter":".*","if-domain":["domain.invalid"]},"action":{"type":"ignore-previous-rules"}}]"#

    /// The file a content blocker extension should hand to Safari: the pre-built
    /// rules when present, otherwise an inert rule file created on demand.
    /// - Parameter entitled: false while nothing is paid for; the inert rule is
    ///   served then, whatever the files contain.
    public static func fileToServe(
        for kind: BlockerKind,
        in container: SharedContainer?,
        entitled: Bool = true,
        fallbackDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> URL {
        if entitled, let url = container?.rulesURL(for: kind), FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        let fallback = fallbackDirectory.appendingPathComponent("inert-\(kind.rawValue).json")
        try Data(inertJSON.utf8).write(to: fallback, options: .atomic)
        return fallback
    }

    /// Atomically stores the final rule JSON for one blocker.
    public static func write(_ json: String, for kind: BlockerKind, in container: SharedContainer) throws {
        try FileManager.default.createDirectory(at: container.blockersDirectory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: container.rulesURL(for: kind), options: .atomic)
    }

    /// Atomically stores the converted rules (without allowed sites) for one blocker.
    public static func writeBase(_ json: String, for kind: BlockerKind, in container: SharedContainer) throws {
        try FileManager.default.createDirectory(at: container.blockersDirectory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: container.baseRulesURL(for: kind), options: .atomic)
    }

    /// Safari rule entries that switch everything off on the given sites and
    /// their subdomains, joined by commas. This is exactly what the converter
    /// produces for `@@||host^$document`. Empty when there are no hosts.
    public static func allowlistEntries(for hosts: [String]) -> String {
        hosts.compactMap { host -> String? in
            let entry: [String: Any] = [
                "trigger": ["url-filter": ".*", "if-domain": ["*" + host]],
                "action": ["type": "ignore-previous-rules"],
            ]
            guard let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        .joined(separator: ",")
    }

    /// Writes `<kind>.json` as the base rules followed by the allowed sites.
    /// Works on the file's tail only, so it is cheap for large rule files.
    /// Does nothing when the base file does not exist yet.
    public static func compose(_ kind: BlockerKind, allowedHosts: [String], in container: SharedContainer) throws {
        let fileManager = FileManager.default
        let base = container.baseRulesURL(for: kind)
        guard fileManager.fileExists(atPath: base.path) else { return }
        let final = container.rulesURL(for: kind)
        let temporary = final.appendingPathExtension("tmp")
        try? fileManager.removeItem(at: temporary)
        try fileManager.copyItem(at: base, to: temporary)

        let entries = allowlistEntries(for: allowedHosts)
        if !entries.isEmpty {
            let handle = try FileHandle(forUpdating: temporary)
            defer { try? handle.close() }
            let size = try handle.seekToEnd()
            let tailLength = min(size, 64)
            try handle.seek(toOffset: size - tailLength)
            let tail = try handle.readToEnd() ?? Data()
            // The rules are a JSON array: insert before its closing bracket.
            guard let bracket = tail.lastIndex(of: UInt8(ascii: "]")) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let offset = size - tailLength + UInt64(bracket - tail.startIndex)
            try handle.truncate(atOffset: offset)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(",\(entries)]".utf8))
        }

        if fileManager.fileExists(atPath: final.path) {
            _ = try fileManager.replaceItemAt(final, withItemAt: temporary)
        } else {
            try fileManager.moveItem(at: temporary, to: final)
        }
    }

    /// Recomposes all six blockers for the current settings.
    public static func composeAll(settings: UserSettings, in container: SharedContainer) throws {
        let hosts = settings.protectionEnabled ? settings.allowlist : []
        for kind in BlockerKind.allCases {
            try compose(kind, allowedHosts: hosts, in: container)
        }
    }
}

extension SharedContainer {
    public func baseRulesURL(for kind: BlockerKind) -> URL {
        blockersDirectory.appendingPathComponent("\(kind.rawValue).base.json")
    }
}
