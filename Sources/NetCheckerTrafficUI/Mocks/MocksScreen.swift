import SwiftUI
import NetCheckerTrafficCore

/// Моки: общий выключатель, наборы из кода и свои правила
struct MocksScreen: View {
    @ObservedObject private var engine = MockEngine.shared
    @State private var draft: MockDraft?
    @State private var isConfirmingClear = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Mock Responses", isOn: $engine.isEnabled)
                } footer: {
                    Text(engine.isEnabled ? "Matching requests get mocked responses." : "All requests go to the server.")
                }
                ForEach(engine.collections) { collection in
                    section(collection.title, rules: engine.rules.filter { $0.collectionID == collection.id })
                }
                section(
                    engine.collections.isEmpty ? "Mocks" : "Other Mocks",
                    rules: engine.rules.filter { $0.collectionID == nil }
                )
            }
            .overlay {
                if engine.rules.isEmpty {
                    EmptyState(
                        "No Mocks", systemImage: "theatermasks",
                        message: engine.hasDeletedCollectionRules
                            ? "Add a mock, or restore the ones from the app code in the menu."
                            : "Open a request and choose Create Mock, or add one here."
                    )
                }
            }
            .inlineTitle("Mocks")
            .toolbar {
                CloseInspectorButton()
                ToolbarItemGroup(placement: .inspectorTrailing) {
                    Button { draft = MockDraft() } label: { Label("Add Mock", systemImage: "plus") }
                    if !engine.rules.isEmpty || engine.hasDeletedCollectionRules {
                        Menu {
                            if engine.hasDeletedCollectionRules {
                                Button { engine.restoreCollections() } label: {
                                    Label("Restore App Mocks", systemImage: "arrow.uturn.backward")
                                }
                            }
                            if !engine.rules.isEmpty {
                                Button(role: .destructive) { isConfirmingClear = true } label: {
                                    Label("Delete All Mocks", systemImage: "trash")
                                }
                            }
                        } label: {
                            Label("More", systemImage: "ellipsis.circle")
                        }
                    }
                }
            }
            .confirmationDialog("Delete all mocks?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
                Button("Delete All", role: .destructive) { engine.deleteRules(ids: engine.rules.map(\.id)) }
            } message: {
                if engine.rules.contains(where: { $0.collectionID != nil }) {
                    Text("Mocks from the app code can be restored later.")
                }
            }
        }
        .sheet(item: $draft) { MockEditorScreen(draft: $0) }
    }

    @ViewBuilder
    private func section(_ title: String, rules: [MockRule]) -> some View {
        if !rules.isEmpty {
            Section(title) {
                ForEach(rules) { rule in
                    row(for: rule)
                }
                .onDelete { offsets in engine.deleteRules(ids: offsets.map { rules[$0].id }) }
            }
        }
    }

    private func row(for rule: MockRule) -> some View {
        MockRow(
            rule: rule,
            overriding: rule.isEnabled ? engine.ruleOverriding(rule) : nil,
            isActive: engine.isEnabled,
            edit: { draft = rule.collectionID == nil ? MockDraft(rule: rule) : .duplicate(of: rule) },
            setEnabled: { isOn in
                engine.setRuleEnabled(id: rule.id, enabled: isOn)
                // Включать правило при выключенных моках имеет смысл, только если оно должно заработать
                if isOn, !engine.isEnabled { engine.isEnabled = true }
            }
        )
    }
}

/// Правило в списке. Нажатие открывает редактор, а для правила из кода — его копию.
private struct MockRow: View {
    let rule: MockRule
    let overriding: MockRule?
    let isActive: Bool
    let edit: () -> Void
    let setEnabled: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(rule.name).font(.subheadline.weight(.medium))
                    Text(target).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(2)
                    HStack(spacing: 8) {
                        MockOutcomeLabel(action: rule.action)
                        if rule.activationCount > 0 {
                            Text("Used \(rule.activationCount)×").foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                    .monospacedDigit()
                    if let overriding {
                        Text("Overridden by \(overriding.name)").font(.caption).foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(rule.collectionID == nil ? "Edits this mock" : "Creates an editable copy")

            Toggle(rule.name, isOn: Binding(get: { rule.isEnabled }, set: setEnabled)).labelsHidden()
        }
        .opacity(isActive || !rule.isEnabled ? 1 : 0.6)
    }

    private var target: String {
        let matching = rule.matching
        let address = matching.path ?? matching.urlPattern ?? matching.host ?? "Any URL"
        let scene = matching.headers.map { headers in
            headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ")
        }
        return ["\(matching.method?.rawValue ?? "ANY") \(address)", scene].compactMap { $0 }.joined(separator: "\n")
    }
}

/// Чем правило отвечает: `200 · 1 KB`, `Timeout`, `Slower by 3 s`
struct MockOutcomeLabel: View {
    let action: MockAction

    var body: some View {
        switch action {
        case .respond(let response):
            Text([
                String(response.statusCode),
                response.body.map { BodySizeFormatter.format(bytes: Int64($0.count)) },
                response.delay.map { "after \(DurationFormatter.format($0))" }
            ].compactMap { $0 }.joined(separator: " · "))
                .foregroundStyle(StatusCategory(statusCode: response.statusCode).tint)
        case .error(let error):
            Text(error.title).foregroundStyle(.red)
        case .delay(let seconds):
            Text("Slower by \(DurationFormatter.format(seconds))").foregroundStyle(.orange)
        case .passthrough:
            Text("Real request").foregroundStyle(.secondary)
        }
    }
}

extension MockError {
    var title: String {
        switch self {
        case .noConnection: return "No Connection"
        case .timeout: return "Timeout"
        case .dnsFailure: return "Host Not Found"
        case .sslError: return "Certificate Error"
        case .custom(let code, let domain, _): return "\(domain) \(code)"
        }
    }

    /// Ошибки, которые можно выбрать в форме
    static let selectable: [MockError] = [.noConnection, .timeout, .dnsFailure, .sslError]
}
