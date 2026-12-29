import SwiftUI
import NetCheckerTrafficCore

/// Действия с отмеченными запросами
struct SelectionActions: View {
    let selection: Set<UUID>
    let share: (TrafficSharing.Destination) -> Void
    let delete: () -> Void

    var body: some View {
        Group {
            Button { share(.copy) } label: { Label("Copy Full API", systemImage: "doc.on.doc") }
            Spacer()
            Button { share(.copyForTelegram) } label: { Label("Copy for Telegram", systemImage: "paperplane") }
            Spacer()
            Menu {
                Button { share(.shareText) } label: { Label("Share as Text…", systemImage: "text.alignleft") }
                Button { share(.shareFile) } label: { Label("Share as .txt File…", systemImage: "doc.text") }
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Spacer()
            Button(role: .destructive, action: delete) { Label("Delete", systemImage: "trash") }
        }
        .disabled(selection.isEmpty)
    }
}

/// Запись, статистика и очистка
struct RequestListMenu: View {
    @ObservedObject private var store = TrafficStore.shared
    let showStatistics: () -> Void

    var body: some View {
        Menu {
            Button(action: showStatistics) { Label("Statistics", systemImage: "chart.bar") }
            Button {
                store.isRecordingEnabled.toggle()
            } label: {
                if store.isRecordingEnabled {
                    Label("Pause Recording", systemImage: "pause")
                } else {
                    Label("Resume Recording", systemImage: "record.circle")
                }
            }
            Button(role: .destructive) {
                store.clear()
            } label: {
                Label("Clear All", systemImage: "trash")
            }
            .disabled(store.records.isEmpty)
        } label: {
            Label("More", systemImage: store.isRecordingEnabled ? "ellipsis.circle" : "pause.circle.fill")
        }
    }
}

/// Все условия отбора в одном меню
struct RequestFilterMenu: View {
    @Binding var filter: TrafficFilter
    let hosts: [String]
    let isActive: Bool

    /// Запросы дольше секунды пользователь уже замечает
    private static let slow: TimeInterval = 1

    var body: some View {
        Menu {
            Toggle("Errors Only", isOn: $filter.onlyErrors)
            Toggle("Mocked Only", isOn: $filter.onlyMocked)
            Toggle("Slower Than 1 s", isOn: Binding(
                get: { filter.minDuration != nil },
                set: { filter.minDuration = $0 ? Self.slow : nil }
            ))
            if MCPServer.shared.isRunning || filter.onlyMCP {
                Toggle("From AI Tools", isOn: $filter.onlyMCP)
            }
            Divider()
            submenu("Status", StatusCategory.allCases, $filter.statusCategories) { $0.shortName }
            submenu("Method", HTTPMethod.allCases, $filter.methods) { $0.rawValue }
            submenu("Type", ContentTypeFilter.allCases, $filter.contentTypes) { $0.displayName }
            if hosts.count > 1 || !filter.hosts.isEmpty {
                submenu("Host", hosts, $filter.hosts) { $0 }
            }
            if isActive {
                Divider()
                Button("Reset Filters", role: .destructive) { filter = TrafficFilter() }
            }
        } label: {
            Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
                .symbolVariant(isActive ? .fill : .none)
        }
    }

    private func submenu<Value: Hashable>(
        _ title: String, _ values: [Value], _ selected: Binding<Set<Value>>, name: @escaping (Value) -> String
    ) -> some View {
        Menu {
            ForEach(values, id: \.self) { value in
                Toggle(name(value), isOn: Binding(
                    get: { selected.wrappedValue.contains(value) },
                    set: { isOn in
                        if isOn { selected.wrappedValue.insert(value) } else { selected.wrappedValue.remove(value) }
                    }
                ))
            }
        } label: {
            if selected.wrappedValue.isEmpty {
                Text(title)
            } else {
                Text("\(title): \(selected.wrappedValue.map(name).sorted().joined(separator: ", "))")
            }
        }
    }
}

/// Сколько запросов прошло через фильтр
struct FilterSummary: View {
    let shown: Int
    let total: Int
    let reset: () -> Void

    var body: some View {
        HStack {
            Text("\(shown) of \(total) requests").foregroundStyle(.secondary)
            Spacer()
            Button("Reset", action: reset).buttonStyle(.borderless)
        }
        .font(.footnote)
        .monospacedDigit()
        .listRowSeparator(.hidden)
    }
}
