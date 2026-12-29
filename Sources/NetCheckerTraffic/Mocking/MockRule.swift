import Foundation

/// Правило мока: каким запросам и что отвечать
public struct MockRule: Codable, Sendable, Identifiable {
    public var id: UUID

    /// Название в списке
    public var name: String

    /// Включено ли правило
    public var isEnabled: Bool

    /// Если подходят несколько правил, срабатывает правило с большим приоритетом,
    /// а при равном — добавленное раньше
    public var priority: Int

    /// Каким запросам отвечать
    public var matching: MockMatching

    /// Что делать с запросом
    public var action: MockAction

    /// Когда перестать срабатывать
    public var limits: MockLimits?

    /// Сколько раз правило сработало с запуска приложения
    public internal(set) var activationCount = 0

    /// Набор, в котором правило описано. `nil` — правило добавлено отдельно.
    public internal(set) var collectionID: String?

    public init(
        id: UUID = UUID(),
        name: String = "",
        isEnabled: Bool = true,
        priority: Int = 0,
        matching: MockMatching,
        action: MockAction,
        limits: MockLimits? = nil
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.priority = priority
        self.matching = matching
        self.action = action
        self.limits = limits
    }

    // Счётчик действует до перезапуска приложения, а правила наборов описаны в коде — их не сохраняем
    private enum CodingKeys: String, CodingKey {
        case id, name, isEnabled, priority, matching, action, limits
    }
}

// MARK: - Action

/// Что делать с запросом, который подошёл под правило
public enum MockAction: Codable, Sendable, Hashable {
    /// Ответить заранее заданным ответом, в сеть не ходить
    case respond(MockResponse)

    /// Вернуть сетевую ошибку
    case error(MockError)

    /// Подождать и выполнить настоящий запрос
    case delay(seconds: TimeInterval)

    /// Выполнить настоящий запрос, даже если подходит другое правило с меньшим приоритетом
    case passthrough
}

// MARK: - Response

/// Ответ мока
public struct MockResponse: Codable, Sendable, Hashable {
    /// Статус-код
    public var statusCode: Int

    /// Заголовки
    public var headers: [String: String]

    /// Тело
    public var body: Data?

    /// Задержка перед ответом в секундах
    public var delay: TimeInterval?

    public init(
        statusCode: Int = 200,
        headers: [String: String] = [:],
        body: Data? = nil,
        delay: TimeInterval? = nil
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
        self.delay = delay
    }

    /// Ответ из строки JSON
    public static func json(_ json: String, statusCode: Int = 200) -> MockResponse {
        MockResponse(statusCode: statusCode, headers: ["Content-Type": "application/json"], body: Data(json.utf8))
    }

    /// Ответ из объекта. `nil`, если объект не кодируется в JSON.
    public static func json(_ object: some Encodable, statusCode: Int = 200) -> MockResponse? {
        (try? JSONEncoder().encode(object)).map {
            MockResponse(statusCode: statusCode, headers: ["Content-Type": "application/json"], body: $0)
        }
    }

    /// Ответ без тела
    public static func empty(statusCode: Int = 200) -> MockResponse {
        MockResponse(statusCode: statusCode)
    }
}

// MARK: - Error

/// Сетевая ошибка мока
public enum MockError: Codable, Sendable, Hashable {
    case noConnection
    case timeout
    case dnsFailure
    case sslError
    case custom(code: Int, domain: String, description: String)

    /// Ошибка, которую получит приложение
    public var nsError: NSError {
        switch self {
        case .noConnection: return URLError(.notConnectedToInternet) as NSError
        case .timeout: return URLError(.timedOut) as NSError
        case .dnsFailure: return URLError(.cannotFindHost) as NSError
        case .sslError: return URLError(.secureConnectionFailed) as NSError
        case .custom(let code, let domain, let description):
            return NSError(domain: domain, code: code, userInfo: [NSLocalizedDescriptionKey: description])
        }
    }
}

// MARK: - Limits

/// Ограничения правила. Счётчик срабатываний обнуляется при запуске приложения и при повторном включении правила.
public struct MockLimits: Codable, Sendable, Hashable {
    /// Сколько раз правило сработает
    public var maxActivations: Int?

    /// До какого момента правило действует
    public var expiresAt: Date?

    public init(maxActivations: Int? = nil, expiresAt: Date? = nil) {
        self.maxActivations = maxActivations
        self.expiresAt = expiresAt
    }

    public static func once() -> MockLimits { MockLimits(maxActivations: 1) }
    public static func times(_ count: Int) -> MockLimits { MockLimits(maxActivations: count) }
    public static func until(_ date: Date) -> MockLimits { MockLimits(expiresAt: date) }

    func allows(activations: Int, at date: Date = Date()) -> Bool {
        if let maxActivations, activations >= maxActivations { return false }
        if let expiresAt, date >= expiresAt { return false }
        return true
    }
}
