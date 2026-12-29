import Foundation
import Combine

/// Хранилище записей. Держит последние `maxRecords` запросов в памяти, на диск ничего не пишет.
@MainActor
public final class TrafficStore: ObservableObject {
    /// Общий экземпляр
    public static let shared = TrafficStore()

    /// Записи в порядке отправки запросов
    @Published public private(set) var records: [TrafficRecord] = []

    /// Записывать ли новые запросы
    @Published public var isRecordingEnabled = true

    /// Сколько последних запросов хранить
    public var maxRecords: Int {
        didSet { evictIfNeeded() }
    }

    /// Порядковый номер каждой записи. При вытеснении старых записей номера остальных не меняются,
    /// сдвигается только `firstNumber`.
    private var numbers: [UUID: Int] = [:]
    private var firstNumber = 0

    public init(maxRecords: Int = 1000) {
        self.maxRecords = maxRecords
    }

    // MARK: - Чтение

    /// Количество записей
    public var count: Int { records.count }

    /// Запись по идентификатору
    public func record(for id: UUID) -> TrafficRecord? {
        index(of: id).map { records[$0] }
    }

    /// Записи, подходящие под фильтр
    public func records(matching filter: TrafficFilter) -> [TrafficRecord] {
        filter.apply(to: records)
    }

    // MARK: - Изменение

    /// Добавить запись
    public func add(_ record: TrafficRecord) {
        guard isRecordingEnabled else { return }
        numbers[record.id] = firstNumber + records.count
        records.append(record)
        evictIfNeeded()
    }

    /// Изменить запись. Если её уже вытеснили, ничего не происходит.
    public func update(id: UUID, with change: (inout TrafficRecord) -> Void) {
        guard let index = index(of: id) else { return }
        var record = records[index]
        change(&record)
        records[index] = record
    }

    /// Удалить все записи
    public func clear() {
        records.removeAll()
        numbers.removeAll()
        firstNumber = 0
    }

    /// Удалить записи
    public func remove(ids: Set<UUID>) {
        records.removeAll { ids.contains($0.id) }
        firstNumber = 0
        numbers = Dictionary(uniqueKeysWithValues: records.enumerated().map { ($0.element.id, $0.offset) })
    }

    // MARK: - Private

    private func index(of id: UUID) -> Int? {
        numbers[id].map { $0 - firstNumber }
    }

    private func evictIfNeeded() {
        let extra = records.count - max(1, maxRecords)
        guard extra > 0 else { return }
        for record in records.prefix(extra) { numbers[record.id] = nil }
        records.removeFirst(extra)
        firstNumber += extra
    }
}
