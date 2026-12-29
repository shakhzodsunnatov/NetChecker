import Combine
import SwiftUI
import NetCheckerTrafficCore

/// Список запросов с учётом фильтра, новые сверху
@MainActor
final class RequestListModel: ObservableObject {
    @Published var filter: TrafficFilter {
        didSet { Self.lastFilter = filter }
    }

    /// Пока пользователь отмечает запросы, список не двигается у него под пальцем
    @Published var isFrozen = false

    @Published private(set) var records: [TrafficRecord] = []
    @Published private(set) var totalCount = 0

    /// Хосты всех запросов, для меню фильтра
    @Published private(set) var hosts: [String] = []

    /// Инспектор открывают и закрывают много раз, фильтр при этом сохраняется
    private static var lastFilter = TrafficFilter()

    private let store: TrafficStore
    private var subscription: AnyCancellable?
    private var search: Task<Void, Never>?
    private var hasNewInput = false
    private var input = (records: [TrafficRecord](), filter: TrafficFilter())

    init(store: TrafficStore? = nil) {
        let store = store ?? .shared
        self.store = store
        filter = Self.lastFilter

        // Приложение может отправлять десятки запросов в секунду, а перерисовывать список так часто незачем
        let records = store.$records.throttle(for: .milliseconds(200), scheduler: DispatchQueue.main, latest: true)
        let filter = $filter.removeDuplicates().debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .prepend(self.filter)
        subscription = Publishers.CombineLatest3(records, filter, $isFrozen)
            .filter { !$2 }
            .sink { [weak self] records, filter, _ in self?.refresh(records, filter) }
    }

    var isFiltered: Bool { filter != TrafficFilter() }

    /// Записи в их текущем состоянии: пока список заморожен, ответ мог прийти
    func currentRecords(_ ids: Set<UUID>) -> [TrafficRecord] {
        ids.compactMap(store.record(for:))
    }

    func resetFilter() {
        filter = TrafficFilter()
    }

    // MARK: - Private

    private func refresh(_ records: [TrafficRecord], _ filter: TrafficFilter) {
        let isSameFilter = input.filter == filter
        input = (records, filter)
        totalCount = records.count
        hosts = Set(records.map(\.host)).filter { !$0.isEmpty }.sorted()

        guard !filter.searchText.isEmpty else {
            search?.cancel()
            search = nil
            self.records = filter.apply(to: records).reversed()
            return
        }
        // Новые запросы не прерывают поиск, иначе при постоянном трафике он бы никогда не закончился
        if search != nil, isSameFilter {
            hasNewInput = true
            return
        }
        search?.cancel()
        startSearch()
    }

    /// Поиск по телам может занять заметное время, поэтому идёт не на главном потоке
    private func startSearch() {
        hasNewInput = false
        let (records, filter) = input
        search = Task {
            let matching = Task.detached(priority: .userInitiated) {
                records.filter { !Task.isCancelled && filter.matches($0) }
            }
            let found = await withTaskCancellationHandler {
                await matching.value
            } onCancel: {
                matching.cancel()
            }
            guard !Task.isCancelled else { return }
            self.records = found.reversed()
            search = nil
            if hasNewInput { startSearch() }
        }
    }
}
