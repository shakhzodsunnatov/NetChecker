import SwiftUI
import NetCheckerTrafficCore

/// Строка формы с началом тела. Нажатие открывает редактор на весь экран.
struct BodyEditorLink: View {
    @Binding var text: String

    var body: some View {
        NavigationLink {
            BodyEditorScreen(text: $text)
        } label: {
            if text.isEmpty {
                Text("Add Body").foregroundStyle(.secondary)
            } else {
                Text(text.prefix(600))
                    .font(.footnote.monospaced())
                    .lineLimit(8)
                    .accessibilityLabel("Edit body")
            }
        }
    }
}

private struct BodyEditorScreen: View {
    @Binding var text: String

    /// Проверка идёт после паузы в наборе: на больших телах она заметна
    @State private var isJSON = false

    var body: some View {
        CodeEditor(text: $text)
            .inlineTitle("Body")
            .toolbar {
                ToolbarItem(placement: .inspectorTrailing) {
                    Button("Format") {
                        // Если текст не читается как JSON, он остаётся как есть
                        if let formatted = JSONFormatter.format(text) { text = formatted }
                    }
                    .disabled(!isJSON)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack {
                    if !text.isEmpty {
                        Label(isJSON ? "Valid JSON" : "Not valid JSON", systemImage: isJSON ? "checkmark" : "exclamationmark.triangle")
                            .labelStyle(.compact)
                            .foregroundStyle(isJSON ? Color.secondary : Color.orange)
                    }
                    Spacer()
                    Text(BodySizeFormatter.format(bytes: Int64(text.utf8.count))).foregroundStyle(.secondary)
                }
                .font(.footnote)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .task(id: text) {
                let text = text
                if text.utf8.count > 50_000 { try? await Task.sleep(nanoseconds: 300_000_000) }
                guard !Task.isCancelled else { return }
                isJSON = await Task.detached { JSONFormatter.isValid(text) }.value
            }
    }
}
