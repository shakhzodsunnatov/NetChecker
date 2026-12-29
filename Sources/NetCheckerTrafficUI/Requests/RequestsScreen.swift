import SwiftUI
import NetCheckerTrafficCore

/// Экраны, на которые можно перейти из списка
enum RequestRoute: Hashable {
    case record(UUID)
    case statistics
}

/// Список запросов. В режиме выбора отмеченные запросы копируются и отправляются вместе.
struct RequestsScreen: View {
    @StateObject private var model = RequestListModel()
    @State private var path: [RequestRoute] = []
    @State private var selection: Set<UUID> = []
    @State private var sheet: RecordSheet?

    var body: some View {
        NavigationStack(path: $path) {
            list
                .inlineTitle(title)
                .pinnedSearch(text: $model.filter.searchText, prompt: "URL, status, headers, body")
                .toolbar { toolbar }
                .navigationDestination(for: RequestRoute.self) { route in
                    switch route {
                    case .record(let id): RequestDetailScreen(id: id, path: $path)
                    case .statistics: StatisticsScreen(records: model.records, isFiltered: model.isFiltered, path: $path)
                    }
                }
        }
        .recordSheet($sheet) { path.append(.record($0)) }
    }

    private var title: String {
        guard model.isFrozen else { return "Requests" }
        return selection.isEmpty ? "Select Requests" : "\(selection.count) Selected"
    }

    // MARK: - Список

    private var list: some View {
        List(selection: $selection) {
            if model.isFiltered, !model.isFrozen {
                FilterSummary(shown: model.records.count, total: model.totalCount, reset: model.resetFilter)
            }
            ForEach(model.records) { record in
                row(for: record)
            }
        }
        .listStyle(.plain)
        .selecting(model.isFrozen)
        .overlay { emptyState }
    }

    @ViewBuilder
    private func row(for record: TrafficRecord) -> some View {
        if model.isFrozen {
            RequestRow(record: record)
        } else {
            NavigationLink(value: RequestRoute.record(record.id)) {
                RequestRow(record: record)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button { share([record.id], to: .copy) } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .tint(.blue)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button { share([record.id], to: .shareText) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                    .tint(.green)
                Button { share([record.id], to: .copyForTelegram) } label: { Label("Telegram", systemImage: "paperplane") }
                    .tint(.cyan)
                    .accessibilityLabel("Copy for Telegram")
            }
            .contextMenu {
                ShareActions { model.currentRecords([record.id]) }
                Divider()
                RecordEditActions(record: { model.currentRecords([record.id]).first }, sheet: $sheet)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.records.isEmpty {
            if model.isFiltered {
                EmptyState("No Matches", systemImage: "magnifyingglass", message: "Try another search or reset the filters.")
            } else {
                EmptyState(
                    "No Requests Yet", systemImage: "network",
                    message: "Requests appear here as soon as the app sends them."
                )
            }
        }
    }

    // MARK: - Панели

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if model.isFrozen {
            ToolbarItem(placement: .inspectorLeading) {
                let isAllSelected = selection.count == model.records.count
                Button(isAllSelected ? "Deselect All" : "Select All") {
                    selection = isAllSelected ? [] : Set(model.records.map(\.id))
                }
                .disabled(model.records.isEmpty)
            }
            ToolbarItem(placement: .inspectorTrailing) {
                Button("Done", action: finishSelecting).fontWeight(.semibold)
            }
            ToolbarItemGroup(placement: .inspectorBottom) {
                SelectionActions(selection: selection, share: { share(selection, to: $0) }, delete: deleteSelected)
            }
        } else {
            CloseInspectorButton()
            ToolbarItemGroup(placement: .inspectorTrailing) {
                RequestFilterMenu(filter: $model.filter, hosts: model.hosts, isActive: model.isFiltered)
                Button("Select") {
                    withAnimation { model.isFrozen = true }
                }
                .disabled(model.records.isEmpty)
                RequestListMenu { path.append(.statistics) }
            }
        }
    }

    // MARK: - Действия

    private func share(_ ids: Set<UUID>, to destination: TrafficSharing.Destination) {
        TrafficSharing.send(model.currentRecords(ids), to: destination)
    }

    private func deleteSelected() {
        TrafficStore.shared.remove(ids: selection)
        finishSelecting()
    }

    private func finishSelecting() {
        withAnimation { model.isFrozen = false }
        selection = []
    }
}

private extension View {
    /// Режим, в котором нажатия отмечают строки. Панель вкладок уступает место действиям с выбранным.
    func selecting(_ isSelecting: Bool) -> some View {
        #if os(iOS)
        environment(\.editMode, .constant(isSelecting ? .active : .inactive))
            .toolbar(isSelecting ? .hidden : .automatic, for: .tabBar)
        #else
        self
        #endif
    }
}
