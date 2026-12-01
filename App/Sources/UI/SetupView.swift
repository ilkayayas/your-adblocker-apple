import Core
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Walks the user through turning the content blockers on in Safari. Shown on
/// first launch and from the home screen while blockers are off.
struct SetupView: View {
    let isFirstRun: Bool
    @Environment(SafariState.self) private var safari
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private let total = BlockerKind.allCases.count

    // Typed as keys so that both variants are looked up in the string catalog.
    private var title: LocalizedStringKey {
        isFirstRun ? "Welcome to Your Adblocker" : "Turn on the content blockers"
    }

    /// Everything is switched on, as far as the system lets us see.
    private var isComplete: Bool {
        safari.allEnabled && safari.webExtensionEnabled != false
    }

    private var dismissTitle: LocalizedStringKey {
        isComplete ? "Done" : "Not now"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 54))
                        .foregroundStyle(.green)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title)
                            .font(.title2.bold())
                        Text("Safari only blocks ads after you switch the content blockers on. It takes a minute and you do it once.")
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        #if os(iOS)
                        step(1, "Open the Settings app")
                        step(2, "Tap Apps, then Safari")
                        step(3, "Tap Extensions")
                        step(4, "Turn on all seven Your Adblocker entries")
                        step(5, "Open the entry named just Your Adblocker and set All Websites to Allow")
                        #else
                        step(1, "Open Safari settings")
                        step(2, "Select the Extensions tab")
                        step(3, "Tick all seven Your Adblocker entries")
                        step(4, "Select the entry named just Your Adblocker and allow it on all websites")
                        #endif
                    }
                    HStack(spacing: 10) {
                        Image(systemName: safari.allEnabled ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(safari.allEnabled ? .green : .secondary)
                        Text("\(safari.enabledCount) of \(total) turned on")
                    }
                    .font(.headline)
                    .accessibilityElement(children: .combine)

                    Text("Everything happens on this device. No account, no tracking.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if !isComplete {
                        Button {
                            Task { await openSettings() }
                        } label: {
                            Text("Open Settings").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                    Button {
                        dismiss()
                    } label: {
                        Text(dismissTitle).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
        .task { await safari.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await safari.refresh() } }
        }
        .interactiveDismissDisabled(isFirstRun && !safari.allEnabled)
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number.formatted())
                .font(.subheadline.bold())
                .frame(width: 26, height: 26)
                .background(Circle().fill(.quaternary))
            Text(text)
        }
    }

    /// Takes the user as close to the switches as the system allows.
    private func openSettings() async {
        if await SafariSettings.open(for: BlockerKind.allCases) { return }
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            await UIApplication.shared.open(url)
        }
        #endif
    }
}
