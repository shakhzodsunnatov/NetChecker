import SwiftUI

/// Заголовки, свёрнутые до нажатия: чаще всего нужно тело
struct HeadersSection: View {
    let headers: [String: String]

    @AppStorage("NetCheckerHeadersExpanded") private var isExpanded = false

    var body: some View {
        if !headers.isEmpty {
            Section {
                DisclosureGroup(isExpanded: $isExpanded) {
                    ForEach(headers.sorted { $0.key < $1.key }, id: \.key) { name, value in
                        FieldRow(name: name, value: value)
                    }
                } label: {
                    HStack {
                        Text("Headers")
                        Spacer()
                        Text(headers.count, format: .number).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// Имя и значение друг под другом: длинные токены и адреса не помещаются в одну строку с именем
struct FieldRow: View {
    let name: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.footnote.monospaced())
        }
        .accessibilityElement(children: .combine)
    }
}
