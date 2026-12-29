import Foundation

/// Настройки перехвата
public struct InterceptorConfiguration: Sendable {
    // MARK: - Что перехватывать

    /// Уровень перехвата
    public var level: InterceptionLevel

    /// Перехватывать только эти хосты (`nil` — все)
    public var captureHosts: Set<String>?

    /// Не трогать эти хосты
    public var ignoreHosts: Set<String>

    /// Перехватывать только эти методы (`nil` — все)
    public var captureMethods: Set<HTTPMethod>?

    /// Не трогать пути, подходящие под эти регулярные выражения
    public var ignorePathPatterns: [String]

    /// Своё условие. Вызывается для каждого запроса на потоке загрузки, поэтому должно быть быстрым.
    public var shouldIntercept: (@Sendable (URLRequest) -> Bool)?

    // MARK: - Что сохранять

    /// Сколько последних запросов хранить
    public var maxRecords: Int

    /// Сохранять тело запроса
    public var captureRequestBody: Bool

    /// Сохранять тело ответа
    public var captureResponseBody: Bool

    /// Тела больше этого размера (в байтах) не сохраняются, запоминается только их размер
    public var maxBodySizeToCapture: Int

    // MARK: - Соединение

    /// Проверка сертификатов
    public var ssl: SSLConfiguration

    /// Приём записей от AI-инструментов
    public var mcp: MCPConfiguration

    // MARK: - Initialization

    public init(
        level: InterceptionLevel = .full,
        captureHosts: Set<String>? = nil,
        ignoreHosts: Set<String> = [],
        captureMethods: Set<HTTPMethod>? = nil,
        ignorePathPatterns: [String] = [],
        maxBodySizeToCapture: Int = 10 * 1024 * 1024,
        maxRecords: Int = 1000,
        captureResponseBody: Bool = true,
        captureRequestBody: Bool = true,
        ssl: SSLConfiguration = SSLConfiguration(),
        mcp: MCPConfiguration = MCPConfiguration(),
        shouldIntercept: (@Sendable (URLRequest) -> Bool)? = nil
    ) {
        self.level = level
        self.captureHosts = captureHosts
        self.ignoreHosts = ignoreHosts
        self.captureMethods = captureMethods
        self.ignorePathPatterns = ignorePathPatterns
        self.maxBodySizeToCapture = maxBodySizeToCapture
        self.maxRecords = maxRecords
        self.captureResponseBody = captureResponseBody
        self.captureRequestBody = captureRequestBody
        self.ssl = ssl
        self.mcp = mcp
        self.shouldIntercept = shouldIntercept
    }

    /// Настройки по умолчанию
    public static var `default`: InterceptorConfiguration {
        InterceptorConfiguration()
    }
}

// MARK: - Interception Level

/// Какие сессии перехватываются
public enum InterceptionLevel: String, Sendable, CaseIterable {
    /// Только `URLSession.shared`
    case basic

    /// Все `URLSession`, созданные после старта
    case full

    /// Только сессии, в которые протокол добавлен вручную
    case manual

    public var displayName: String {
        switch self {
        case .basic: return "Shared session only"
        case .full: return "All sessions"
        case .manual: return "Manually added sessions"
        }
    }
}

// MARK: - MCP Configuration

/// Настройки MCP-сервера
public struct MCPConfiguration: Sendable {
    /// Запускать сервер вместе с перехватом
    public var enabled: Bool

    /// Порт
    public var port: UInt16

    /// Максимальный размер одного запроса в байтах
    public var maxPayloadSize: Int

    /// Если задан, сервер отвечает только на запросы с заголовком `Authorization: Bearer <token>`
    public var token: String?

    public init(
        enabled: Bool = false,
        port: UInt16 = 9876,
        maxPayloadSize: Int = 5 * 1024 * 1024,
        token: String? = nil
    ) {
        self.enabled = enabled
        self.port = port
        self.maxPayloadSize = maxPayloadSize
        self.token = token
    }
}

// MARK: - SSL

/// Настройки проверки сертификатов
public struct SSLConfiguration: Sendable {
    public var trustMode: SSLTrustMode

    public init(trustMode: SSLTrustMode = .strict) {
        self.trustMode = trustMode
    }
}

/// Каким сертификатам доверять
public enum SSLTrustMode: Sendable {
    /// Стандартная проверка iOS
    case strict

    /// Принимать любой сертификат этих хостов: самоподписанный, просроченный или выданный прокси
    case allowSelfSigned(hosts: Set<String>)

    /// Принимать любой сертификат любого хоста. Только для отладки.
    case allowAll

    /// Своя проверка
    case custom(@Sendable (SecTrust, String) -> Bool)

    /// Решение для хоста: `true` — доверять, `false` — отклонить, `nil` — стандартная проверка iOS
    func decision(for host: String, trust: SecTrust) -> Bool? {
        switch self {
        case .strict:
            return nil
        case .allowSelfSigned(let hosts):
            return hosts.contains { $0.caseInsensitiveCompare(host) == .orderedSame } ? true : nil
        case .allowAll:
            return true
        case .custom(let check):
            return check(trust, host)
        }
    }
}
