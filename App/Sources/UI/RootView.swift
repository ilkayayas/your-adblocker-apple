import SwiftUI

struct RootView: View {
    @Environment(ProtectionEngine.self) private var engine
    @Environment(SafariState.self) private var safari
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("setupShown") private var setupShown = false
    @State private var showsFirstRun = false
    @State private var showsPaywall = false
    @State private var showsDNSScreen = false
    @Environment(Store.self) private var store
    @Environment(DNSController.self) private var dns

    var body: some View {
        NavigationStack {
            HomeView()
                .navigationDestination(isPresented: $showsDNSScreen) {
                    DNSProtectionView()
                }
        }
        .sheet(isPresented: $showsFirstRun, onDismiss: {
            setupShown = true
            // After the setup steps, offer the free trial once.
            if !store.state().isActive { showsPaywall = true }
        }) {
            SetupView(isFirstRun: true)
        }
        .sheet(isPresented: $showsPaywall) {
            PaywallView()
        }
        .task {
            await safari.refresh()
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-showDNS") {
                showsDNSScreen = true // for screenshots
            } else if arguments.contains("-showPaywall") {
                showsPaywall = true // for screenshots and UI tests
            } else if arguments.contains("-showSetup") {
                showsFirstRun = true // for screenshots and UI tests
            } else if !setupShown, !safari.allEnabled, !arguments.contains("-skipSetup") {
                showsFirstRun = true
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await safari.refresh()
                await store.refresh()
                await dns.sync(settings: engine.settings)
                await engine.start()
            }
        }
    }
}
