import SwiftUI

/// App settings. The open-source licence notice is reachable from here only
/// (Settings → About → Open-source licenses), by product decision.
struct SettingsView: View {
    @Environment(Store.self) private var store

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "\(short) (\(build))"
    }

    var body: some View {
        Form {
            Section("Purchases") {
                Button("Restore Purchases") {
                    Task { await store.restore() }
                }
                .disabled(store.isWorking)
                if let error = store.lastError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            }
            Section("About") {
                LabeledContent("Version", value: version)
                NavigationLink("Open-source licenses") {
                    LicensesView()
                }
                .accessibilityIdentifier("open-source-licenses")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
    }
}

/// The GPL notice, the components and filter lists with their licences, the
/// address of the source code and the full licence text.
struct LicensesView: View {
    private struct Item: Identifiable {
        let name: String
        let license: String
        var id: String { name }
    }

    private let components = [
        Item(name: "SafariConverterLib", license: "GPL-3.0"),
        Item(name: "@adguard/safari-extension", license: "GPL-3.0"),
        Item(name: "@adguard/scriptlets", license: "GPL-3.0"),
        Item(name: "@adguard/extended-css", license: "GPL-3.0"),
        Item(name: "AdGuard DnsLibs", license: "Apache-2.0"),
        Item(name: "webextension-polyfill", license: "MPL-2.0"),
        Item(name: "swift-psl", license: "MIT"),
        Item(name: "PunycodeSwift", license: "MIT"),
    ]

    private let lists = [
        Item(name: "AdGuard filters", license: "GPL-3.0"),
        Item(name: "EasyList (in AdGuard Base)", license: "GPL-3.0 / CC BY-SA 3.0"),
        Item(name: "AdGuard DNS filter", license: "GPL-3.0"),
        Item(name: "Scam Blocklist by DurableNapkin", license: "MIT"),
        Item(name: "Your Adblocker filter", license: "GPL-3.0"),
    ]

    private var sourceURL: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "SourceCodeURL") as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
    }

    var body: some View {
        Form {
            Section {
                Text("Your Adblocker is free software. You can redistribute it and modify it under the terms of the GNU General Public License, version 3.")
                Text("It is distributed without any warranty, not even the implied warranty of merchantability or fitness for a particular purpose. See the license for details.")
            }
            Section("License") {
                NavigationLink("GNU General Public License, version 3") {
                    LicenseTextView()
                }
                .accessibilityIdentifier("license-text")
            }
            Section("Source code") {
                if let sourceURL {
                    Link(sourceURL.absoluteString, destination: sourceURL)
                } else {
                    Text("The address will be published with the app.").foregroundStyle(.secondary)
                }
            }
            Section("Components") {
                ForEach(components) { item in
                    LabeledContent(item.name, value: item.license)
                }
            }
            Section("Filter lists") {
                ForEach(lists) { item in
                    LabeledContent(item.name, value: item.license)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Open-source licenses")
    }
}

private struct LicenseTextView: View {
    private let text: String = Bundle.main.url(forResource: "LICENSE", withExtension: nil)
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("The license text is in English, the language in which it is legally binding.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text(verbatim: text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("License")
    }
}
