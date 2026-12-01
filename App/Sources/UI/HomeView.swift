import Core
import SwiftUI

struct HomeView: View {
    @Environment(ProtectionEngine.self) private var engine
    @Environment(SafariState.self) private var safari
    @State private var showsSetup = false
    @State private var showsPaywall = false
    @Environment(Store.self) private var store

    var body: some View {
        Form {
            Section {
                StatusHeader()
                licenseRow
                Toggle("Safari protection", isOn: protectionBinding)
                    .accessibilityIdentifier("protection")
                    .disabled(!store.state().isActive)
                if safari.hasLoaded, !safari.allEnabled {
                    Button {
                        showsSetup = true
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(BlockerKind.allCases.count - safari.enabledCount) of \(BlockerKind.allCases.count) content blockers are off")
                                    .foregroundStyle(.primary)
                                Text("Turn them on in Safari settings")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                }
                if safari.allEnabled, safari.webExtensionEnabled == false {
                    Button {
                        showsSetup = true
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("The Your Adblocker extension is off")
                                    .foregroundStyle(.primary)
                                Text("Turn it on in Safari settings to block more ads, including YouTube ads")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                }
            } footer: {
                Text("Blocking inside pages works in Safari. Other browsers and apps are not covered yet.")
            }

            Section("What to block") {
                ForEach(FilterCategory.allCases, id: \.self) { category in
                    Toggle(isOn: categoryBinding(category)) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(category.title)
                                Text(category.subtitle).font(.footnote).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: category.symbol)
                                .frame(width: 28)
                        }
                    }
                    .accessibilityIdentifier("category-\(category.rawValue)")
                }
            }
            .disabled(!engine.settings.protectionEnabled)

            Section {
                Toggle(isOn: youtubeBinding) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("YouTube ads")
                            Text("Plays ads in the player fast and muted and skips them when possible")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "play.rectangle")
                            .frame(width: 28)
                    }
                }
                .accessibilityIdentifier("youtube")
            } footer: {
                Text("Works on youtube.com in Safari. Ads inside the YouTube app cannot be blocked.")
            }
            .disabled(!engine.settings.protectionEnabled)

            Section {
                NavigationLink {
                    DNSProtectionView()
                } label: {
                    Label {
                        LabeledContent {
                            Text(dnsSummary)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("DNS protection")
                                Text("Blocks ad and tracker domains in all apps and browsers")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "network.badge.shield.half.filled")
                            .frame(width: 28)
                    }
                }
                .accessibilityIdentifier("dns-protection")
            }

            Section {
                NavigationLink {
                    RegionalFiltersView()
                } label: {
                    LabeledContent("Regional filters", value: regionalSummary)
                }
                .accessibilityIdentifier("regional-filters")
                NavigationLink {
                    AllowlistView()
                } label: {
                    LabeledContent("Allowed sites", value: engine.settings.allowlist.count.formatted())
                }
                .accessibilityIdentifier("allowed-sites")
            }

            Section {
                LabeledContent("Last checked") {
                    if let date = engine.lastUpdateCheck {
                        Text(date, format: .relative(presentation: .named))
                    } else {
                        Text("Never")
                    }
                }
                Button("Update now") {
                    Task { await engine.updateLists(force: true) }
                }
                .disabled(engine.activity != .idle)
                NavigationLink("Details") {
                    DetailsView()
                }
            } header: {
                Text("Filter lists")
            } footer: {
                if let error = engine.lastError {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Your Adblocker")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    SettingsView()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier("settings")
            }
        }
        .sheet(isPresented: $showsSetup) {
            SetupView(isFirstRun: false)
        }
        .sheet(isPresented: $showsPaywall) {
            PaywallView()
        }
    }

    /// Trial and purchase state, with the way to the purchase screen.
    @ViewBuilder private var licenseRow: some View {
        switch store.state() {
        case .lifetime:
            EmptyView()
        case .trial:
            Button { showsPaywall = true } label: {
                LabeledContent {
                    Text("Unlock")
                } label: {
                    Text("Free trial: \(store.entitlement.trialDaysLeft(at: Date()) ?? 0) days left")
                        .foregroundStyle(.primary)
                }
            }
            .accessibilityIdentifier("license-row")
        case .trialExpired:
            Button { showsPaywall = true } label: {
                LabeledContent {
                    Text("Unlock")
                } label: {
                    Text("Your free trial has ended").foregroundStyle(.primary)
                }
            }
            .accessibilityIdentifier("license-row")
        case .none:
            Button { showsPaywall = true } label: {
                Text("Start 7-day free trial")
            }
            .accessibilityIdentifier("license-row")
        }
    }

    private var protectionBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.protectionEnabled },
            set: { value in Task { await engine.update { $0.protectionEnabled = value } } }
        )
    }

    @Environment(DNSController.self) private var dns

    private var dnsSummary: LocalizedStringKey {
        guard engine.settings.dns.enabled else { return "Off" }
        switch dns.status {
        case .active: return "On"
        case .needsApproval: return "Needs your approval"
        case .starting: return "Starting…"
        default: return "Off"
        }
    }

    private var youtubeBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.youtube.enabled },
            set: { value in Task { await engine.update { $0.youtube.enabled = value } } }
        )
    }

    private func categoryBinding(_ category: FilterCategory) -> Binding<Bool> {
        Binding(
            get: { engine.settings.enabledCategories.contains(category) },
            set: { value in
                Task {
                    await engine.update {
                        if value { $0.enabledCategories.insert(category) } else { $0.enabledCategories.remove(category) }
                    }
                }
            }
        )
    }

    private var regionalSummary: String {
        let ids = engine.settings.effectiveRegionalFilterIDs(preferredLanguages: engine.preferredLanguages)
        if ids.isEmpty { return String(localized: "None") }
        return ids.map { RegionalFilterNames.name(for: $0) }.joined(separator: ", ")
    }
}

/// Large status line at the top of the home screen.
private struct StatusHeader: View {
    @Environment(ProtectionEngine.self) private var engine
    @Environment(SafariState.self) private var safari

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 38))
                .foregroundStyle(color)
                .frame(width: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Group {
                    switch engine.activity {
                    case .idle: Text(detail)
                    case .updatingLists: Text("Checking for filter updates…")
                    case .converting: Text("Preparing rules…")
                    case .reloading: Text("Loading rules into Safari…")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if engine.activity != .idle {
                ProgressView()
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    @Environment(Store.self) private var store
    private var isLocked: Bool { !store.state().isActive }
    private var isOn: Bool { engine.settings.protectionEnabled && !isLocked }
    private var needsSetup: Bool { safari.hasLoaded && safari.enabledCount == 0 }

    private var symbol: String {
        if isLocked { return "lock.shield" }
        if !isOn { return "shield.slash" }
        return needsSetup ? "exclamationmark.shield" : "checkmark.shield.fill"
    }

    private var color: Color {
        if !isOn { return .secondary }
        return needsSetup ? .orange : .green
    }

    private var title: LocalizedStringKey {
        if isLocked { return "Protection is not active" }
        if !isOn { return "Protection is off" }
        return needsSetup ? "Almost ready" : "Protection is on"
    }

    private var detail: LocalizedStringKey {
        if isLocked {
            return store.state() == .trialExpired
                ? "Unlock lifetime access to block ads again"
                : "Start the free trial to block ads"
        }
        if !isOn { return "Ads and trackers are not blocked" }
        if needsSetup { return "Turn on the content blockers in Safari" }
        let count = engine.status?.totalRuleCount ?? 0
        return "\(count) rules active in Safari"
    }
}
