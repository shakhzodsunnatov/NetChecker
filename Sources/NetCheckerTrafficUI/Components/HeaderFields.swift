import SwiftUI

/// Заголовок в форме. Пока его редактируют, имя может быть пустым или повторяться.
struct HeaderField: Identifiable, Equatable {
    let id = UUID()
    var name = ""
    var value = ""

    static func fields(from headers: [String: String]) -> [HeaderField] {
        headers.sorted { $0.key < $1.key }.map { HeaderField(name: $0.key, value: $0.value) }
    }

    /// Пустые имена пропускаются, из одинаковых остаётся последний
    static func headers(from fields: [HeaderField]) -> [String: String] {
        fields.reduce(into: [:]) { headers, field in
            let name = field.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            headers[name] = field.value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

/// Список заголовков внутри секции формы
struct HeaderFieldsEditor: View {
    @Binding var fields: [HeaderField]

    var body: some View {
        ForEach($fields) { $field in
            VStack(alignment: .leading, spacing: 4) {
                TextField("Name", text: $field.name)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                TextField("Value", text: $field.value, axis: .vertical)
                    .font(.footnote.monospaced())
                    .lineLimit(1...6)
            }
            .codeInput()
        }
        .onDelete { fields.remove(atOffsets: $0) }

        Button("Add Header") { fields.append(HeaderField()) }
    }
}
