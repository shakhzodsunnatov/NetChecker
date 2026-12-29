import SwiftUI
import NetCheckerTrafficCore

/// Экраны, которые открываются поверх запроса
enum RecordSheet: Identifiable {
    case edit(TrafficRecord)
    case mock(TrafficRecord)

    var id: String {
        switch self {
        case .edit(let record): return "edit-\(record.id)"
        case .mock(let record): return "mock-\(record.id)"
        }
    }
}

/// Что можно сделать с запросом, кроме отправки
struct RecordEditActions: View {
    let record: () -> TrafficRecord?
    @Binding var sheet: RecordSheet?

    var body: some View {
        Button {
            sheet = record().map(RecordSheet.edit)
        } label: {
            Label("Edit & Retry", systemImage: "arrow.clockwise")
        }
        Button {
            sheet = record().map(RecordSheet.mock)
        } label: {
            Label("Create Mock", systemImage: "theatermasks")
        }
    }
}

extension View {
    /// - Parameter onSent: отправлен запрос из редактора, передаётся идентификатор его записи
    func recordSheet(_ sheet: Binding<RecordSheet?>, onSent: @escaping (UUID) -> Void) -> some View {
        self.sheet(item: sheet) { sheet in
            switch sheet {
            case .edit(let record): RequestEditorScreen(record: record, onSent: onSent)
            case .mock(let record): MockEditorScreen(draft: MockDraft(record: record))
            }
        }
    }
}
