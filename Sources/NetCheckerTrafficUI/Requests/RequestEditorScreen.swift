import SwiftUI
import NetCheckerTrafficCore

/// Изменить запрос и отправить его снова
struct RequestEditorScreen: View {
    let onSent: (UUID) -> Void

    @State private var draft: RequestDraft
    @State private var problem: RequestDraft.Problem?
    @Environment(\.dismiss) private var dismiss

    private let isBodyMissing: Bool

    init(record: TrafficRecord, onSent: @escaping (UUID) -> Void) {
        self.onSent = onSent
        _draft = State(initialValue: RequestDraft(record: record))
        isBodyMissing = record.request.body == nil && record.requestSize > 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Method", selection: $draft.method) {
                        ForEach(HTTPMethod.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    TextField("https://", text: $draft.url, axis: .vertical)
                        .font(.footnote.monospaced())
                        .codeInput()
                        .accessibilityLabel("URL")
                } footer: {
                    if let problem { Text(problem.localizedDescription).foregroundStyle(.red) }
                }
                Section {
                    if let binary = draft.binaryBody {
                        LabeledContent("Binary Data", value: BodySizeFormatter.format(bytes: Int64(binary.count)))
                        Button("Remove", role: .destructive) { draft.removeBinaryBody() }
                    } else {
                        BodyEditorLink(text: $draft.body)
                    }
                } header: {
                    Text("Body")
                } footer: {
                    if isBodyMissing { Text("The original body was too large to keep, so it won’t be sent.") }
                }
                Section("Headers") {
                    HeaderFieldsEditor(fields: $draft.headers)
                }
            }
            .formStyle(.grouped)
            .inlineTitle("Edit & Retry")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send", action: send)
                }
            }
        }
    }

    private func send() {
        do {
            let id = RequestSender.send(try draft.request())
            dismiss()
            if TrafficInterceptor.shared.isRunning, TrafficStore.shared.isRecordingEnabled {
                onSent(id)
            } else {
                ToastCenter.shared.show("Sent. Recording is paused", systemImage: "paperplane")
            }
        } catch {
            problem = error as? RequestDraft.Problem
        }
    }
}
