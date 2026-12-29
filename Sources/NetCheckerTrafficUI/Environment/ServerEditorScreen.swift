import SwiftUI
import NetCheckerTrafficCore

/// Добавить свой сервер, например локальный или ветку тестового стенда
struct ServerEditorScreen: View {
    struct Target: Identifiable {
        var id: String { group + (environment?.name ?? "") }
        let group: String
        let environment: ServerEnvironment?
    }

    let target: Target

    @ObservedObject private var store = EnvironmentStore.shared
    @State private var name: String
    @State private var kind: ServerEnvironment.Kind
    @State private var address: String
    @State private var headers: [HeaderField]
    @State private var allowsSelfSigned: Bool
    @Environment(\.dismiss) private var dismiss

    init(target: Target) {
        self.target = target
        let environment = target.environment
        _name = State(initialValue: environment?.name ?? "")
        _kind = State(initialValue: environment?.kind ?? .custom)
        _address = State(initialValue: environment?.baseURL.absoluteString ?? "https://")
        _headers = State(initialValue: HeaderField.fields(from: environment?.headers ?? [:]))
        _allowsSelfSigned = State(initialValue: environment?.allowsSelfSignedCertificate ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).disabled(target.environment != nil)
                    TextField("https://dev.example.com", text: $address).font(.footnote.monospaced()).codeInput()
                    Picker("Type", selection: $kind) {
                        ForEach(ServerEnvironment.Kind.allCases, id: \.self) { Text($0.displayName) }
                    }
                } footer: {
                    if isNameTaken {
                        Text("A server with this name already exists.").foregroundStyle(.red)
                    }
                }
                Section {
                    Toggle("Allow Any Certificate", isOn: $allowsSelfSigned)
                } footer: {
                    Text("For local servers with a self-signed certificate.")
                }
                Section {
                    HeaderFieldsEditor(fields: $headers)
                } header: {
                    Text("Headers")
                } footer: {
                    Text("Added to every request to this server.")
                }
            }
            .formStyle(.grouped)
            .inlineTitle(target.environment == nil ? "New Server" : "Server")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(baseURL == nil || trimmedName.isEmpty || isNameTaken)
                }
            }
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isNameTaken: Bool {
        guard target.environment == nil else { return false }
        return store.groups.first { $0.name == target.group }?.environments.contains { $0.name == trimmedName } ?? false
    }

    private var baseURL: URL? {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false else { return nil }
        return url
    }

    private func save() {
        guard let baseURL else { return }
        let environment = ServerEnvironment(
            name: trimmedName,
            kind: kind,
            baseURL: baseURL,
            headers: HeaderField.headers(from: headers),
            variables: target.environment?.variables ?? [:],
            allowsSelfSignedCertificate: allowsSelfSigned
        )
        store.saveCustom(environment, in: target.group)
        dismiss()
    }
}
