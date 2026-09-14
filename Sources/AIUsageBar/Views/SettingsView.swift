import SwiftUI

/// Simple settings: rotation, refresh, provider toggles/order, credentials.
struct SettingsView: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        Form {
            Section("Data Source") {
                Toggle("Demo data (mock, no network)", isOn: $store.demoMode)
            }

            Section("Rotation") {
                Toggle("Enable rotation", isOn: $store.rotationEnabled)
                Toggle("Compact menu text (G 46%)", isOn: $store.compactMenuBar)
                    .disabled(!store.rotationEnabled)
                Picker("Interval", selection: $store.rotationInterval) {
                    Text("2 seconds").tag(2.0)
                    Text("4 seconds").tag(4.0)
                    Text("8 seconds").tag(8.0)
                }
                .disabled(!store.rotationEnabled)
                .pickerStyle(.segmented)
            }

            Section("Refresh") {
                Picker("Every", selection: $store.refreshInterval) {
                    Text("1 minute").tag(60.0)
                    Text("5 minutes").tag(300.0)
                    Text("15 minutes").tag(900.0)
                }
                .pickerStyle(.segmented)
            }

            Section("Providers") {
                ForEach(Array(store.enabledOrder.enumerated()), id: \.element) { index, id in
                    HStack {
                        Text(id.displayName).frame(width: 130, alignment: .leading)
                        Spacer()
                        Button {
                            withAnimation { store.moveUp(id) }
                        } label: {
                            Image(systemName: "arrow.up")
                        }
                        .disabled(index == 0)
                        .buttonStyle(.borderless)
                        Button {
                            withAnimation { store.moveDown(id) }
                        } label: {
                            Image(systemName: "arrow.down")
                        }
                        .disabled(index == store.enabledOrder.count - 1)
                        .buttonStyle(.borderless)
                        Button {
                            Task { await store.refresh(id, manual: true) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Text("All providers are always shown in the dropdown; the arrows control menu-bar rotation order.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            MiniMaxSettingsSection(store: store)
            DeepSeekSettingsSection(store: store)

            Section("About") {
                LabeledContent("Version", value: "Phase 1")
                Text("API keys and tokens are stored in the macOS Keychain and never logged.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
    }
}

// MARK: - MiniMax

struct MiniMaxSettingsSection: View {
    @ObservedObject var store: UsageStore
    @State private var apiKey: String = ""
    @State private var host: String = UserDefaults.standard.string(forKey: "minimax_host") ?? ""
    @State private var testResult: String = ""

    var body: some View {
        Section("MiniMax (Token Plan)") {
            SecureField("Subscription / API Key", text: $apiKey)
                .onSubmit { saveKey() }
            TextField("Host (CN: https://www.minimaxi.com / Intl: https://www.minimax.io)", text: $host)
                .onSubmit {
                    UserDefaults.standard.set(host, forKey: "minimax_host")
                }
            HStack {
                Button("Save Key") { saveKey() }
                Button("Test Connection") {
                    Task {
                        await store.refresh(.minimax, manual: true)
                        testResult = store.snapshots[.minimax]?.message
                            ?? (store.snapshots[.minimax]?.status == .available ? "OK" : "Failed")
                    }
                }
                .disabled(apiKey.isEmpty && KeychainService.readString(account: "minimax_api_key") == nil)
            }
            if !testResult.isEmpty {
                Text(testResult).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func saveKey() {
        guard !apiKey.isEmpty else { return }
        _ = KeychainService.saveString(apiKey, account: "minimax_api_key")
        apiKey = ""
        testResult = "Key saved to Keychain"
        UserDefaults.standard.set(host, forKey: "minimax_host")
    }
}

// MARK: - DeepSeek

struct DeepSeekSettingsSection: View {
    @ObservedObject var store: UsageStore
    @State private var apiKey: String = ""
    @State private var testResult: String = ""

    var body: some View {
        Section("DeepSeek (API Balance)") {
            SecureField("API Key (sk-...)", text: $apiKey)
                .onSubmit { saveKey() }
            HStack {
                Button("Save Key") { saveKey() }
                Button("Test Connection") {
                    Task {
                        await store.refresh(.deepseek, manual: true)
                        testResult = store.snapshots[.deepseek]?.message
                            ?? (store.snapshots[.deepseek]?.status == .available ? "OK" : "Failed")
                    }
                }
                .disabled(apiKey.isEmpty && KeychainService.readString(account: "deepseek_api_key") == nil)
            }
            if !testResult.isEmpty {
                Text(testResult).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func saveKey() {
        guard !apiKey.isEmpty else { return }
        _ = KeychainService.saveString(apiKey, account: "deepseek_api_key")
        apiKey = ""
        testResult = "Key saved to Keychain"
    }
}
