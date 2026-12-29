import SwiftUI
import NetCheckerTrafficCore

/// Настройки самого инспектора
struct SettingsScreen: View {
    @ObservedObject private var settings = InspectorSettings.shared
    @ObservedObject private var store = TrafficStore.shared
    @ObservedObject private var server = MCPServer.shared
    @State private var isConfirmingClear = false

    var body: some View {
        NavigationStack {
            Form {
                #if os(iOS)
                launchers
                #endif
                Section("Recording") {
                    Toggle("Record Requests", isOn: $store.isRecordingEnabled)
                    LabeledContent("Stored", value: "\(store.count.formatted()) of \(store.maxRecords.formatted())")
                    Button("Clear Requests", role: .destructive) { isConfirmingClear = true }
                        .disabled(store.count == 0)
                }
                Section {
                    Toggle("Hide Tokens and Passwords", isOn: $settings.hidesSecrets)
                } header: {
                    Text("Sharing")
                } footer: {
                    Text("Replaces authorization headers, cookies, tokens and passwords with *** in everything you copy or share.")
                }
                Section {
                    NavigationLink {
                        MCPScreen()
                    } label: {
                        LabeledContent("AI Tools (MCP)", value: server.isRunning ? "On" : "Off")
                    }
                }
                Section("About") {
                    LabeledContent("Version", value: NetChecker.version)
                    if let url = URL(string: "https://github.com/shakhzodsunnatov/NetChecker") {
                        Link("GitHub", destination: url)
                    }
                }
            }
            .formStyle(.grouped)
            .inlineTitle("Settings")
            .toolbar { CloseInspectorButton() }
            .confirmationDialog("Clear all requests?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) { store.clear() }
            }
        }
    }

    private var launchers: some View {
        Section {
            Toggle("Floating Button", isOn: launcher(.button))
            Toggle("Shake Device", isOn: launcher(.shake))
        } header: {
            Text("Open NetChecker With")
        } footer: {
            if settings.launchers.isEmpty {
                Text("NetChecker will open only from code, with NetChecker.show().").foregroundStyle(.orange)
            } else if settings.launchers.contains(.button) {
                Text("Drag the button to any side of the screen. A red number shows new errors.")
            }
        }
    }

    private func launcher(_ launcher: NetCheckerConfiguration.Launchers) -> Binding<Bool> {
        Binding(
            get: { settings.launchers.contains(launcher) },
            set: { settings.set(launcher, enabled: $0) }
        )
    }
}
