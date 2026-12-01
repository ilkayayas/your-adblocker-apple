import Core
import StoreKit
import SwiftUI

/// Explains the free trial and the one-time purchase and lets the user start
/// either. Everything the user needs to decide is on this one screen: how long
/// the trial is, what stops afterwards and what it costs.
struct PaywallView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let state = store.state()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 54))
                        .foregroundStyle(.green)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title(state)).font(.title2.bold())
                        Text(terms).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        feature("Blocks ads and trackers in Safari")
                        feature("Speeds through YouTube ads in Safari")
                        feature("One purchase for iPhone, iPad and Mac")
                        feature("No subscription, no account, no tracking")
                    }
                    if let error = store.lastError {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                    if store.productsLoaded, store.lifetimeProduct == nil, !Self.isScreenshotRun {
                        Text("Purchases are not available right now. Check your connection and try again.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(24)
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if state == .none {
                        Button {
                            Task { await store.startTrial(); closeIfActive() }
                        } label: {
                            Text("Start 7-day free trial").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(store.trialProduct == nil && !Self.isScreenshotRun)
                        .accessibilityIdentifier("start-trial")
                    }
                    if state != .lifetime {
                        Button {
                            Task { await store.buyLifetime(); closeIfActive() }
                        } label: {
                            Text("Unlock lifetime access for \(priceText)").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(state == .none ? AnyButtonStyle(.bordered) : AnyButtonStyle(.borderedProminent))
                        .controlSize(.large)
                        .disabled(store.lifetimeProduct == nil && !Self.isScreenshotRun)
                        .accessibilityIdentifier("buy-lifetime")
                    }
                    HStack {
                        Button("Restore Purchases") {
                            Task { await store.restore(); closeIfActive() }
                        }
                        .accessibilityIdentifier("restore")
                        Spacer()
                        Button(state.isActive ? "Done" : "Not now") { dismiss() }
                            .accessibilityIdentifier("close-paywall")
                    }
                    .font(.subheadline)
                    .padding(.top, 2)
                }
                .disabled(store.isWorking)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
        .task { if !store.productsLoaded { await store.loadProducts() } }
    }

    /// Screenshots are taken without a StoreKit connection; the screen is then
    /// drawn as it looks with the products loaded. Development builds only.
    private static var isScreenshotRun: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-screenshotMode")
        #else
        false
        #endif
    }

    /// The price as the App Store shows it to this user; the USD price before the
    /// product has loaded.
    private var priceText: String {
        store.lifetimeProduct?.displayPrice ?? "$9.99"
    }

    private func title(_ state: Entitlement.State) -> LocalizedStringKey {
        switch state {
        case .none: "Try Your Adblocker free for 7 days"
        case .trial: "Keep your protection"
        case .trialExpired: "Your free trial has ended"
        case .lifetime: "Lifetime access is unlocked"
        }
    }

    private var terms: LocalizedStringKey {
        "The trial is free for 7 days. When it ends, all protection turns off unless you unlock lifetime access for \(priceText). That is a one-time purchase, not a subscription."
    }

    private func feature(_ text: LocalizedStringKey) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "checkmark").foregroundStyle(.green)
        }
    }

    private func closeIfActive() {
        if store.state().isActive { dismiss() }
    }
}

/// Lets one button switch between two built-in styles.
private struct AnyButtonStyle: PrimitiveButtonStyle {
    private let make: (Configuration) -> AnyView

    init<S: PrimitiveButtonStyle>(_ style: S) {
        make = { AnyView(style.makeBody(configuration: $0)) }
    }

    func makeBody(configuration: Configuration) -> some View {
        make(configuration)
    }
}
