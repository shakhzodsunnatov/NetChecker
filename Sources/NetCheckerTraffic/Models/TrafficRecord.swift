import Foundation

/// Состояние записи трафика
public enum TrafficRecordState: Codable, Sendable, Hashable {
    case pending
    case completed
    case failed(TrafficError)
    case cancelled

    public var displayName: String {
        switch self {
        case .pending: return "Pending"
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }
}

/// Полная запись сетевого запроса
public struct TrafficRecord: Codable, Sendable, Identifiable, Hashable {
    // MARK: - Identity

    /// Уникальный идентификатор
    public let id: UUID

    /// Временная метка начала запроса
    public let timestamp: Date

    // MARK: - State

    /// Общая длительность запроса
    public var duration: TimeInterval

    /// Состояние записи
    public var state: TrafficRecordState

    // MARK: - Request/Response

    /// Данные запроса
    public let request: RequestData

    /// Данные ответа (nil если pending/failed)
    public var response: ResponseData?

    // MARK: - Timing

    /// Детальные тайминги
    public var timings: RequestTimings?

    // MARK: - Error & Metadata

    /// Ошибка (если state == .failed)
    public var error: TrafficError?

    /// Метаданные
    public var metadata: TrafficMetadata

    /// История редиректов
    public var redirects: [RedirectHop]

    // MARK: - Initialization

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        duration: TimeInterval = 0,
        state: TrafficRecordState = .pending,
        request: RequestData,
        response: ResponseData? = nil,
        timings: RequestTimings? = nil,
        error: TrafficError? = nil,
        metadata: TrafficMetadata? = nil,
        redirects: [RedirectHop] = []
    ) {
        self.id = id
        self.timestamp = timestamp
        self.duration = duration
        self.state = state
        self.request = request
        self.response = response
        self.timings = timings
        self.error = error
        self.metadata = metadata ?? TrafficMetadata(from: request.url)
        self.redirects = redirects
    }

    /// Создать из URLRequest
    public init(from urlRequest: URLRequest) {
        self.init(request: RequestData(from: urlRequest))
    }

    // MARK: - Computed Properties

    /// URL запроса
    public var url: URL {
        request.url
    }

    /// HTTP-метод
    public var method: HTTPMethod {
        request.method
    }

    /// Статус-код ответа
    public var statusCode: Int? {
        response?.statusCode
    }

    /// Категория статуса
    public var statusCategory: StatusCategory? {
        response?.statusCategory
    }

    /// Хост
    public var host: String {
        metadata.host
    }

    /// Путь
    public var path: String {
        metadata.path
    }

    /// Ответ получен (или подставлен моком) и он успешный
    public var isSuccess: Bool {
        response?.statusCategory == .success
    }

    /// Сетевая ошибка или ответ 4xx/5xx
    public var isError: Bool {
        if case .failed = state { return true }
        return response?.isError ?? false
    }

    /// Ответ или ошибку подставил мок
    public var isMocked: Bool {
        metadata.mockName != nil
    }

    /// Форматированная длительность
    public var formattedDuration: String {
        state == .pending ? "…" : DurationFormatter.format(duration)
    }

    /// Размер запроса
    public var requestSize: Int64 {
        request.bodySize
    }

    /// Размер ответа
    public var responseSize: Int64 {
        response?.bodySize ?? 0
    }

    // MARK: - Mutating Methods

    /// Завершить запрос с ответом
    public mutating func complete(with response: ResponseData, timings: RequestTimings? = nil, at date: Date = Date()) {
        self.response = response
        self.timings = timings
        self.duration = date.timeIntervalSince(timestamp)
        self.state = .completed
    }

    /// Пометить как неудавшийся. Отмена запроса самим приложением ошибкой не считается.
    public mutating func fail(with error: Error, timings: RequestTimings? = nil, at date: Date = Date()) {
        let trafficError = TrafficError(from: error)
        self.timings = timings
        self.duration = date.timeIntervalSince(timestamp)
        if trafficError.category == .cancelled {
            self.state = .cancelled
        } else {
            self.error = trafficError
            self.state = .failed(trafficError)
        }
    }
}

// MARK: - Hashable

extension TrafficRecord {
    /// Сравнивается и состояние: иначе SwiftUI не перерисует строку, когда придёт ответ
    public static func == (lhs: TrafficRecord, rhs: TrafficRecord) -> Bool {
        lhs.id == rhs.id && lhs.state == rhs.state && lhs.duration == rhs.duration
            && lhs.redirects.count == rhs.redirects.count
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
