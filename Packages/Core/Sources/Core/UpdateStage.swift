import Foundation

/// Where the staged rebuild of the Safari rules stands. It is persisted so that
/// work can continue across background wake-ups, each of which is short:
/// download lists → convert → reload blockers → idle.
public enum UpdateStage: String, Codable, Sendable {
    /// Nothing pending.
    case idle
    /// Lists or settings changed; the rule files must be rebuilt.
    case convert
    /// Rule files were rebuilt; Safari must load them.
    case reload
}

extension SharedContainer {
    public var updateStageURL: URL { rootURL.appendingPathComponent("update-state.json") }

    public func loadUpdateStage() -> UpdateStage {
        guard let data = try? Data(contentsOf: updateStageURL),
              let stage = try? JSONDecoder().decode(UpdateStage.self, from: data)
        else { return .idle }
        return stage
    }

    public func save(_ stage: UpdateStage) {
        try? JSONEncoder().encode(stage).write(to: updateStageURL, options: .atomic)
    }
}
