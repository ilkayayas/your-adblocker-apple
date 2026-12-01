import Core
import SwiftUI

/// Per-blocker numbers and problems, for the curious and for support.
struct DetailsView: View {
    @Environment(ProtectionEngine.self) private var engine
    @Environment(SafariState.self) private var safari

    var body: some View {
        Form {
            Section {
                ForEach(BlockerKind.allCases, id: \.self) { kind in
                    row(kind)
                }
            } header: {
                Text("Content blockers")
            } footer: {
                Text("Safari allows up to 150,000 rules per content blocker.")
            }
            if let status = engine.status {
                Section {
                    LabeledContent("Rules in Safari", value: status.totalRuleCount.formatted())
                    LabeledContent("Advanced rules", value: status.advancedRuleCount.formatted())
                    LabeledContent("Rules left out", value: status.totalDiscardedRuleCount.formatted())
                    LabeledContent("Prepared") {
                        Text(status.builtAt, format: .dateTime.day().month().hour().minute())
                    }
                } footer: {
                    if status.totalDiscardedRuleCount > 0 {
                        Text("Some rules did not fit within Safari's limits. Turning off a category or a regional filter makes room.")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Details")
    }

    @ViewBuilder private func row(_ kind: BlockerKind) -> some View {
        let blocker = engine.status?.blockers[kind]
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                if let blocker {
                    Text("\(blocker.ruleCount) rules")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let error = blocker.reloadError {
                        Text("Safari could not load these rules: \(error)")
                            .font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            Spacer()
            if safari.enabled[kind] == true {
                Label("On", systemImage: "checkmark.circle.fill")
                    .labelStyle(.iconOnly).foregroundStyle(.green)
            } else {
                Label("Off", systemImage: "xmark.circle")
                    .labelStyle(.iconOnly).foregroundStyle(.secondary)
            }
        }
    }
}
