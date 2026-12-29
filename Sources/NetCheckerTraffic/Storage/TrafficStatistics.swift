import Foundation

/// Сводка по набору записей
public struct TrafficStatistics: Sendable {
    /// Все запросы
    public let totalRequests: Int

    /// Запросы с ответом 2xx
    public let successfulRequests: Int

    /// Сетевые ошибки и ответы 4xx/5xx
    public let failedRequests: Int

    /// Запросы без ответа
    public let pendingRequests: Int

    /// Получено байт
    public let bytesReceived: Int64

    /// Отправлено байт
    public let bytesSent: Int64

    /// Среднее время ответа. Ответы моков не учитываются.
    public let averageDuration: TimeInterval

    /// Половина ответов быстрее этого времени
    public let medianDuration: TimeInterval

    /// 95% ответов быстрее этого времени
    public let p95Duration: TimeInterval

    /// Запросы по хостам, от самого частого
    public let hosts: [HostSummary]

    /// Количество ответов по категориям статус-кодов
    public let statusCategories: [StatusCategory: Int]

    /// Самые медленные запросы
    public let slowest: [TrafficRecord]

    public struct HostSummary: Sendable, Identifiable {
        public var id: String { host }
        public let host: String
        public let requests: Int
        public let errors: Int
    }

    public init(from records: [TrafficRecord]) {
        totalRequests = records.count
        successfulRequests = records.count { $0.isSuccess }
        failedRequests = records.count { $0.isError }
        pendingRequests = records.count { $0.state == .pending }
        bytesReceived = records.reduce(0) { $0 + $1.responseSize }
        bytesSent = records.reduce(0) { $0 + $1.requestSize }

        let timed = records.filter { $0.state == .completed && !$0.isMocked }.sorted { $0.duration < $1.duration }
        averageDuration = timed.isEmpty ? 0 : timed.reduce(0) { $0 + $1.duration } / Double(timed.count)
        medianDuration = Self.percentile(0.5, of: timed)
        p95Duration = Self.percentile(0.95, of: timed)
        slowest = timed.suffix(5).reversed()

        hosts = Dictionary(grouping: records, by: \.host)
            .map { HostSummary(host: $0.key, requests: $0.value.count, errors: $0.value.count { $0.isError }) }
            .sorted { ($1.requests, $0.host) < ($0.requests, $1.host) }
        statusCategories = records.reduce(into: [:]) { result, record in
            if let category = record.statusCategory { result[category, default: 0] += 1 }
        }
    }

    /// Доля успешных среди завершённых запросов, от 0 до 1
    public var successRate: Double {
        let finished = totalRequests - pendingRequests
        return finished > 0 ? Double(successfulRequests) / Double(finished) : 0
    }

    private static func percentile(_ fraction: Double, of sorted: [TrafficRecord]) -> TimeInterval {
        guard !sorted.isEmpty else { return 0 }
        let rank = Int((Double(sorted.count) * fraction).rounded(.up))
        return sorted[min(max(rank, 1), sorted.count) - 1].duration
    }
}

private extension Sequence {
    func count(where predicate: (Element) -> Bool) -> Int {
        reduce(0) { predicate($1) ? $0 + 1 : $0 }
    }
}
