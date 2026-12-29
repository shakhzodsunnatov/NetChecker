import SwiftUI
import NetCheckerTrafficCore

/// Приём записей от AI-инструментов: сервер и сценарии, которые они прислали
struct MCPScreen: View {
    @ObservedObject private var server = MCPServer.shared
    @ObservedObject private var tracker = MCPFlowTracker.shared

    var body: some View {
        List {
            Section {
                Toggle("Server", isOn: Binding(
                    get: { server.isRunning },
                    set: { InspectorSettings.shared.setMCPEnabled($0) }
                ))
                if server.isRunning {
                    LabeledContent("Address") {
                        Button(server.connectionURL) {
                            TrafficSharing.copy(server.connectionURL, message: "Address copied")
                        }
                        .font(.footnote.monospaced())
                        .accessibilityHint("Copies the address")
                    }
                    LabeledContent("Received", value: server.requestCount.formatted())
                }
            } footer: {
                if let error = server.lastError {
                    Text(error).foregroundStyle(.red)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        if server.isRunning {
                            Text("Set NETCHECKER_URL in .mcp.json to this address. Tap it to copy.")
                        }
                        Text("Claude Code and Cursor can read the requests of this app and send their own through it. Anyone in the same network can connect while the server is on.")
                    }
                }
            }
            flows("In Progress", tracker.activeFlows)
            flows("Completed", tracker.completedFlows)
        }
        .inlineTitle("AI Tools")
        .toolbar {
            if !tracker.completedFlows.isEmpty || !tracker.activeFlows.isEmpty {
                ToolbarItem(placement: .inspectorTrailing) {
                    Button("Clear") { tracker.clear() }
                }
            }
        }
    }

    @ViewBuilder
    private func flows(_ title: String, _ flows: [MCPFlow]) -> some View {
        if !flows.isEmpty {
            Section(title) {
                ForEach(flows) { flow in
                    NavigationLink {
                        MCPFlowScreen(flow: flow)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(flow.name)
                            HStack(spacing: 8) {
                                Text(flow.source.toolName)
                                Text("^[\(flow.entries.count) step](inflect: true)")
                                if flow.errorCount > 0 {
                                    Text("^[\(flow.errorCount) error](inflect: true)").foregroundStyle(.red)
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

/// Шаги одного сценария и то, что из них можно получить
private struct MCPFlowScreen: View {
    let flow: MCPFlow

    var body: some View {
        List {
            if let description = flow.flowDescription, !description.isEmpty {
                Section { Text(description) }
            }
            Section("Steps") {
                ForEach(flow.entries) { MCPStepRow(entry: $0) }
            }
            Section {
                Button("Create Mocks from Responses") {
                    let count = MCPTestGenerator.applyMockRules(from: flow)
                    let message = count == 0 ? "No API calls in this flow" : "\(count) mocks created"
                    ToastCenter.shared.show(message, systemImage: count == 0 ? "exclamationmark.triangle" : "checkmark")
                }
                Button("Copy Swift Test") {
                    TrafficSharing.copy(MCPTestGenerator.generateTestCode(from: flow), message: "Test copied")
                }
            }
        }
        .inlineTitle(flow.name)
    }
}

private struct MCPStepRow: View {
    let entry: MCPFlowEntry

    var body: some View {
        let record = TrafficStore.shared.record(for: entry.id)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(entry.operationType.displayName, systemImage: entry.operationType.systemImage)
                    .labelStyle(.compact)
                    .foregroundStyle(entry.operationType.tint)
                Spacer()
                if let record { StatusBadge(record: record) }
            }
            .font(.subheadline)
            if let record {
                Text("\(record.method.rawValue) \(record.path)")
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
            }
            ForEach(entry.violations, id: \.self) { violation in
                Text("\(violation.field): expected \(violation.expected), got \(violation.actual)")
                    .font(.caption)
                    .foregroundStyle(violation.severity >= .error ? .red : .orange)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
