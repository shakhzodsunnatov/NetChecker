import SwiftUI
import NetCheckerTrafficCore

/// Создание и изменение мока. Главное — адрес и ответ, редкие настройки спрятаны в «More Options».
struct MockEditorScreen: View {
    @State private var draft: MockDraft
    @State private var showsOptions: Bool
    @Environment(\.dismiss) private var dismiss

    init(draft: MockDraft) {
        _draft = State(initialValue: draft)
        // Если редкие настройки уже заданы, пользователь должен их видеть
        _showsOptions = State(initialValue: draft.usesOptions)
    }

    var body: some View {
        NavigationStack {
            Form {
                target
                outcome
                if draft.outcome == .respond {
                    Section("Response Body") { responseBody }
                }
                options
            }
            .formStyle(.grouped)
            .inlineTitle("Mock")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!draft.isValid)
                }
            }
        }
    }

    // MARK: - Секции

    private var target: some View {
        Section {
            Picker("Method", selection: $draft.method) {
                Text("Any").tag(HTTPMethod?.none)
                ForEach(HTTPMethod.allCases, id: \.self) { Text($0.rawValue).tag(HTTPMethod?.some($0)) }
            }
            Picker("Match By", selection: $draft.address) {
                ForEach(MockDraft.Address.allCases, id: \.self) { Text($0.rawValue) }
            }
            switch draft.address {
            case .path: addressField("/v1/users", text: $draft.path)
            case .pattern: addressField("*/v1/users*", text: $draft.pattern)
            }
        } header: {
            Text("Request")
        } footer: {
            switch draft.address {
            case .path: Text("Matches this exact path on any server, with any query.")
            case .pattern: Text("Matches a part of the URL. Use * for any characters.")
            }
        }
    }

    private func addressField(_ prompt: String, text: Binding<String>) -> some View {
        TextField(prompt, text: text, axis: .vertical).font(.footnote.monospaced()).codeInput()
    }

    private var outcome: some View {
        Section("Result") {
            Picker("Result", selection: $draft.outcome) {
                ForEach(MockDraft.Outcome.allCases, id: \.self) { Text($0.rawValue) }
            }
            switch draft.outcome {
            case .respond:
                LabeledContent("Status Code") {
                    TextField("200", value: $draft.statusCode, format: .number.grouping(.never))
                        .multilineTextAlignment(.trailing)
                        .numberInput()
                }
                SecondsField(title: "Delay", seconds: $draft.responseDelay)
            case .error:
                Picker("Error", selection: $draft.error) {
                    ForEach(errors, id: \.self) { Text($0.title) }
                }
            case .delay:
                SecondsField(title: "Delay", seconds: $draft.delay)
            case .passthrough:
                EmptyView()
            }
        }
    }

    /// Ошибка, заданная в коде, тоже должна быть в списке, иначе она потеряется при сохранении
    private var errors: [MockError] {
        MockError.selectable.contains(draft.error) ? MockError.selectable : MockError.selectable + [draft.error]
    }

    @ViewBuilder
    private var responseBody: some View {
        if let binary = draft.binaryBody {
            LabeledContent("Binary Data", value: BodySizeFormatter.format(bytes: Int64(binary.count)))
            Button("Remove", role: .destructive) { draft.removeBinaryBody() }
        } else {
            BodyEditorLink(text: $draft.body)
        }
        Menu("Use Template") {
            ForEach(MockTemplate.all) { template in
                Button(template.title) { draft.apply(template.response) }
            }
        }
    }

    private var options: some View {
        Section {
            DisclosureGroup("More Options", isExpanded: $showsOptions) {
                LabeledContent("Name") {
                    TextField("Optional", text: $draft.name).multilineTextAlignment(.trailing)
                }
                LabeledContent("Host") {
                    TextField("Any", text: $draft.host).multilineTextAlignment(.trailing).codeInput()
                }
                LabeledContent("Body Contains") {
                    TextField("Anything", text: $draft.bodyContains)
                        .multilineTextAlignment(.trailing)
                        .autocorrectionDisabled()
                }
                LabeledContent("Stop After") {
                    TextField("Never", value: $draft.maxUses, format: .number)
                        .multilineTextAlignment(.trailing)
                        .numberInput()
                }
                Stepper("Priority: \(draft.priority)", value: $draft.priority, in: -100...100)
                NavigationLink("Request Headers (\(draft.requestHeaders.count))") {
                    HeadersEditorScreen(
                        title: "Request Headers", note: "The request must contain all of these headers.",
                        fields: $draft.requestHeaders
                    )
                }
                if draft.outcome == .respond {
                    NavigationLink("Response Headers (\(draft.responseHeaders.count))") {
                        HeadersEditorScreen(title: "Response Headers", note: nil, fields: $draft.responseHeaders)
                    }
                }
            }
        }
    }

    // MARK: - Сохранение

    private func save() {
        let engine = MockEngine.shared
        let rule = draft.rule
        if engine.rules.contains(where: { $0.id == rule.id }) {
            engine.updateRule(rule)
        } else {
            engine.addRule(rule)
            // Новый мок создают, чтобы он сразу заработал
            engine.isEnabled = true
        }
        dismiss()
        ToastCenter.shared.show("Mock saved", systemImage: "checkmark")
    }
}

private extension MockDraft {
    var usesOptions: Bool {
        !host.isEmpty || !bodyContains.isEmpty || !requestHeaders.isEmpty || maxUses != nil || priority != 0
    }
}

/// Готовые ответы. Нужны редко, поэтому живут в меню редактора, а не в списке моков.
private struct MockTemplate: Identifiable {
    var id: String { title }
    let title: String
    let response: MockResponse

    static let all = [
        MockTemplate(title: "Empty Object", response: MockPresets.emptyObject),
        MockTemplate(title: "Empty Array", response: MockPresets.emptyArray),
        MockTemplate(title: "401 Unauthorized", response: MockPresets.unauthorized),
        MockTemplate(title: "403 Forbidden", response: MockPresets.forbidden),
        MockTemplate(title: "404 Not Found", response: MockPresets.notFound),
        MockTemplate(title: "429 Too Many Requests", response: MockPresets.tooManyRequests),
        MockTemplate(title: "500 Server Error", response: MockPresets.serverError),
        MockTemplate(title: "503 Unavailable", response: MockPresets.serviceUnavailable)
    ]
}

/// Заголовки на отдельном экране, чтобы не растягивать форму
private struct HeadersEditorScreen: View {
    let title: String
    let note: String?
    @Binding var fields: [HeaderField]

    var body: some View {
        Form {
            Section {
                HeaderFieldsEditor(fields: $fields)
            } footer: {
                if let note { Text(note) }
            }
        }
        .formStyle(.grouped)
        .inlineTitle(title)
    }
}

/// Поле с задержкой в секундах
private struct SecondsField: View {
    let title: String
    @Binding var seconds: TimeInterval

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField("0", value: $seconds, format: .number)
                    .multilineTextAlignment(.trailing)
                    .numberInput(allowsFraction: true)
                Text("s").foregroundStyle(.secondary)
            }
        }
    }
}

private extension View {
    func numberInput(allowsFraction: Bool = false) -> some View {
        #if os(iOS)
        keyboardType(allowsFraction ? .decimalPad : .numberPad)
        #else
        self
        #endif
    }
}
