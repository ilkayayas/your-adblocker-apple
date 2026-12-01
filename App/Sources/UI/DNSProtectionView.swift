import Core
import SwiftUI

struct DNSProtectionView: View {
    @Environment(ProtectionEngine.self) private var engine
    @Environment(DNSController.self) private var dns
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var newNetwork = ""
    @AppStorage("connectivityAssistNoticeDismissed") private var connectivityAssistNoticeDismissed = false

    private var settings: DNSProtection { engine.settings.dns }

    /// The provider choice belongs to the "Filtering service" method.
    private var showsService: Bool {
        #if DNS_TUNNEL_ENABLED
        settings.mode == .native
        #else
        true
        #endif
    }

    var body: some View {
        Form {
            Section {
                Toggle("DNS protection", isOn: binding(\.enabled))
                    .disabled(!store.state().isActive)
                    .accessibilityIdentifier("dns-enabled")
                statusRow
            } footer: {
                if !store.state().isActive {
                    Text("Start the free trial or unlock lifetime access to use DNS protection.")
                } else {
                    Text("DNS protection stops apps and browsers from reaching known ad and tracker domains. It cannot hide ads inside pages or block ads in the YouTube app.")
                }
            }

            if settings.enabled, dns.status == .needsApproval, showsService {
                Section("One more step") {
                    #if os(iOS)
                    Text("iOS asks you to choose the DNS setting yourself: open Settings, then General, VPN & Device Management, DNS, and select Your Adblocker.")
                    #else
                    Text("macOS asks you to turn the DNS setting on yourself: open System Settings, then Network, Filters, and enable Your Adblocker.")
                    #endif
                }
            }

            #if DNS_TUNNEL_ENABLED
            Section {
                Picker("Method", selection: binding(\.mode)) {
                    Text("On this device").tag(DNSProtection.Mode.local)
                    Text("Filtering service").tag(DNSProtection.Mode.native)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("dns-method")
            } footer: {
                if settings.mode == .local {
                    Text("Your Adblocker filters DNS on this device with its own lists and your allowed sites. Only DNS requests pass through it; your other traffic and your IP address are untouched, and nothing is sent to us. iOS shows this as a VPN because it uses the same system feature.")
                }
            }
            #endif

            #if os(iOS) && DNS_TUNNEL_ENABLED
            if settings.enabled, settings.mode == .local, #available(iOS 27, *), !connectivityAssistNoticeDismissed {
                Section {
                    Text("On iOS 27, Connectivity Assist can send some DNS requests over cellular data when Wi-Fi is weak, which goes around this filter. To prevent that, turn Connectivity Assist off in Settings, Wi-Fi. The Filtering service method is not affected.")
                    Button("Got it") { connectivityAssistNoticeDismissed = true }
                } header: {
                    Label("Connectivity Assist", systemImage: "exclamationmark.triangle.fill")
                }
            }
            #endif

            if showsService {
            Section {
                Picker("Filtering service", selection: binding(\.providerID)) {
                    Text("Not chosen").tag("")
                    ForEach(DNSProvider.all) { provider in
                        Text(provider.name).tag(provider.id)
                    }
                    Text("Custom address").tag(DNSProvider.customID)
                }
                if settings.providerID == DNSProvider.customID {
                    TextField("https://dns.example.com/dns-query", text: binding(\.customURL))
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                    if settings.nativeServerURL == nil {
                        Text("Enter a DNS-over-HTTPS address that starts with https://")
                            .font(.footnote).foregroundStyle(.red)
                    }
                }
            } header: {
                Text("How it works")
            } footer: {
                Text("With this method your DNS requests go, encrypted, to the service you choose, and that service decides what to block with its own lists. Your Adblocker's lists and allowed sites do not apply to it.")
                Text("These services are run by others and are not affiliated with Your Adblocker.")
            }
            }

            Section {
                ForEach(settings.wifiExceptions, id: \.self) { name in
                    HStack {
                        Text(name)
                        Spacer()
                        Button(role: .destructive) {
                            change { $0.wifiExceptions.removeAll { $0 == name } }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Remove \(name)"))
                    }
                }
                HStack {
                    TextField("Network name", text: $newNetwork)
                        .autocorrectionDisabled()
                        .onSubmit(addNetwork)
                    Button("Add", action: addNetwork)
                        .disabled(newNetwork.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Wi-Fi networks without DNS protection")
            } footer: {
                Text("DNS protection turns off while the device is on these networks, for example at work where a company filter is required.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("DNS protection")
        .task { await dns.refreshStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await dns.refreshStatus() } }
        }
    }

    @ViewBuilder private var statusRow: some View {
        switch dns.status {
        case .active:
            Label("DNS protection is on", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .starting:
            Label("Starting…", systemImage: "hourglass").foregroundStyle(.secondary)
        case .needsApproval:
            Label("Needs your approval", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .off:
            Label("DNS protection is off", systemImage: "circle.dashed").foregroundStyle(.secondary)
        case .failed(let message):
            Text("The setting could not be saved: \(message)").foregroundStyle(.red)
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<DNSProtection, Value>) -> Binding<Value> {
        Binding(
            get: { engine.settings.dns[keyPath: keyPath] },
            set: { value in change { $0[keyPath: keyPath] = value } }
        )
    }

    /// Saves a change and applies it to the system.
    private func change(_ edit: @escaping (inout DNSProtection) -> Void) {
        Task {
            await engine.update { settings in
                edit(&settings.dns)
                // Until the tunnel is part of the build, Native is the only method.
                #if !DNS_TUNNEL_ENABLED
                settings.dns.mode = .native
                #endif
            }
            await dns.sync(settings: engine.settings)
        }
    }

    private func addNetwork() {
        let name = newNetwork
        newNetwork = ""
        change { $0.addWiFiException(name) }
    }
}
