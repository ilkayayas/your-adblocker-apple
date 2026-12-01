import Core
import SwiftUI

struct AllowlistView: View {
    @Environment(ProtectionEngine.self) private var engine
    @State private var input = ""
    @State private var showsInvalid = false

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("example.com", text: $input)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                        .onSubmit(add)
                    Button("Add", action: add)
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                if showsInvalid {
                    Text("Enter a site address such as example.com.").foregroundStyle(.red)
                } else {
                    Text("Nothing is blocked on these sites.")
                }
            }
            if !engine.settings.allowlist.isEmpty {
                Section {
                    ForEach(engine.settings.allowlist, id: \.self) { host in
                        HStack {
                            Text(host)
                            Spacer()
                            Button(role: .destructive) {
                                remove(host)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("Remove \(host)"))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Allowed sites")
    }

    private func add() {
        guard let host = UserSettings.normalizedHost(input) else {
            showsInvalid = true
            return
        }
        showsInvalid = false
        input = ""
        Task {
            await engine.update { settings in
                if !settings.allowlist.contains(host) {
                    settings.allowlist.append(host)
                    settings.allowlist.sort()
                }
            }
        }
    }

    private func remove(_ host: String) {
        Task { await engine.update { $0.allowlist.removeAll { $0 == host } } }
    }
}
