import ContentBlockerConverter
import Core
import Foundation

/// Converts AdGuard rules to Safari rule JSON with SafariConverterLib.
public struct SafariRuleConverter: Core.RuleConverter, @unchecked Sendable {
    private let safariVersion: SafariVersion

    /// - Parameter safariVersion: rule syntax to target; defaults to the running OS.
    public init(safariVersion: SafariVersion = .autodetect()) {
        self.safariVersion = safariVersion
    }

    public func convert(rules: [String], maxJSONBytes: Int) -> ConversionOutput {
        let result = ContentBlockerConverter().convertArray(
            rules: rules,
            safariVersion: safariVersion,
            advancedBlocking: true,
            maxJsonSizeBytes: maxJSONBytes
        )
        let advanced = (result.advancedRulesText ?? "")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
        return ConversionOutput(
            json: result.safariRulesJSON,
            safariRuleCount: result.safariRulesCount,
            advancedRules: advanced,
            discardedRuleCount: result.discardedSafariRules,
            errorCount: result.errorsCount
        )
    }
}

/// Distributes filter list lines over the blockers, honouring
/// `!#safari_cb_affinity` directives inside the lists.
public enum AffinityGrouping {
    /// - Parameter lists: lines of each filter list with the blocker it belongs to by default.
    public static func group(_ lists: [(blocker: BlockerKind, lines: [String])]) -> [BlockerKind: [String]] {
        let grouped = AffinityRulesGrouper.group(rules: lists.map { ($0.blocker.converterType, $0.lines) })
        var result: [BlockerKind: [String]] = [:]
        for (type, rules) in grouped {
            result[BlockerKind(type), default: []] += rules
        }
        return result
    }
}

extension BlockerKind {
    var converterType: ContentBlockerType {
        switch self {
        case .general: .general
        case .privacy: .privacy
        case .security: .security
        case .annoyances: .socialWidgetsAndAnnoyances
        case .other: .other
        case .custom: .custom
        }
    }

    init(_ type: ContentBlockerType) {
        switch type {
        case .general: self = .general
        case .privacy: self = .privacy
        case .security: self = .security
        case .socialWidgetsAndAnnoyances: self = .annoyances
        case .other: self = .other
        case .custom: self = .custom
        }
    }
}
