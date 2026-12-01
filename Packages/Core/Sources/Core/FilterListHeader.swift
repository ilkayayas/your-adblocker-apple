import CryptoKit
import Foundation

/// Metadata from the comment header of an AdGuard filter list.
public struct FilterListHeader: Equatable, Sendable {
    public var title: String?
    public var version: String?
    /// How long the list stays fresh, from `! Expires:`.
    public var expires: TimeInterval?
    public var checksum: String?

    /// Used when a list does not state `! Expires:`.
    public static let defaultExpires: TimeInterval = 5 * 24 * 3600

    public init(text: String) {
        // The header is at the top; stop at the first rule.
        for rawLine in text.split(whereSeparator: \.isNewline).prefix(40) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("!") else { break }
            let content = line.dropFirst().trimmingCharacters(in: .whitespaces)
            guard let colon = content.firstIndex(of: ":") else { continue }
            let key = content[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = content[content.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "title": title = value
            case "version": version = value
            case "expires": expires = Self.parseExpires(value)
            case "checksum": checksum = value
            default: break
            }
        }
    }

    /// Parses values such as `5 days (update frequency)`, `12 hours` or `1 day`.
    static func parseExpires(_ value: String) -> TimeInterval? {
        let parts = value.lowercased().split(separator: " ")
        guard let first = parts.first, let amount = Double(first), amount > 0 else { return nil }
        let unit = parts.dropFirst().first ?? "days"
        if unit.hasPrefix("hour") { return amount * 3600 }
        if unit.hasPrefix("day") { return amount * 24 * 3600 }
        return nil
    }

    /// Checks the `! Checksum:` line (Adblock Plus convention: Base64 MD5 of the
    /// text without the checksum line, without `\r` and with empty lines collapsed).
    /// Returns nil when the list has no checksum line.
    public static func checksumIsValid(_ text: String) -> Bool? {
        var expected: String?
        var kept: [Substring] = []
        // Splitting on "\n" and omitting empty parts also collapses blank lines.
        // "\r\n" is a single Character in Swift, so drop "\r" before looking at "\n".
        let normalized = text.replacingOccurrences(of: "\r", with: "")
        for line in normalized.split(separator: "\n") {
            if expected == nil, let value = checksumValue(of: line) {
                expected = value
            } else {
                kept.append(line)
            }
        }
        guard let expected else { return nil }
        var body = kept.joined(separator: "\n")
        if normalized.hasSuffix("\n") { body += "\n" }
        let digest = Insecure.MD5.hash(data: Data(body.utf8))
        let actual = Data(digest).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return actual == expected.replacingOccurrences(of: "=", with: "")
    }

    private static func checksumValue(of line: Substring) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("!") else { return nil }
        let content = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
        guard content.lowercased().hasPrefix("checksum"), let colon = content.firstIndex(of: ":") else { return nil }
        return content[content.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
}
