import Core
import SwiftUI

struct RegionalFiltersView: View {
    @Environment(ProtectionEngine.self) private var engine

    var body: some View {
        Form {
            Section {
                Toggle("Choose automatically", isOn: automaticBinding)
            } footer: {
                Text("Uses the languages of this device. Each regional filter adds rules for sites in that language.")
            }
            Section {
                ForEach(sortedIDs, id: \.self) { id in
                    Toggle(RegionalFilterNames.name(for: id), isOn: binding(for: id))
                }
            }
            .disabled(engine.settings.regionalFilterIDs == nil)
        }
        .formStyle(.grouped)
        .navigationTitle("Regional filters")
    }

    private var sortedIDs: [Int] {
        RegionalFilters.allFilterIDs.sorted {
            RegionalFilterNames.name(for: $0).compare(RegionalFilterNames.name(for: $1), locale: .current) == .orderedAscending
        }
    }

    private var effective: [Int] {
        engine.settings.effectiveRegionalFilterIDs(preferredLanguages: engine.preferredLanguages)
    }

    private var automaticBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.regionalFilterIDs == nil },
            set: { automatic in
                let current = effective
                Task { await engine.update { $0.regionalFilterIDs = automatic ? nil : current } }
            }
        )
    }

    private func binding(for id: Int) -> Binding<Bool> {
        Binding(
            get: { effective.contains(id) },
            set: { value in
                var ids = effective
                if value { ids.append(id) } else { ids.removeAll { $0 == id } }
                Task { await engine.update { $0.regionalFilterIDs = ids } }
            }
        )
    }
}
