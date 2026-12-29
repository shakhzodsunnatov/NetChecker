import Foundation

/// Сервер, на который можно переключить приложение: Production, Staging, Development
public struct ServerEnvironment: Codable, Sendable, Identifiable, Hashable {
    /// Назначение сервера. Влияет только на цвет в интерфейсе.
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case production
        case staging
        case development
        case local
        case custom

        public var displayName: String { rawValue.capitalized }
    }

    public var id: String { name }

    /// Название, уникальное внутри группы
    public var name: String

    public var kind: Kind

    /// Адрес сервера, при необходимости с путём: `https://dev.example.com/api`
    public var baseURL: URL

    /// Заголовки, которые добавляются к запросам на этот сервер
    public var headers: [String: String]

    /// Значения, которые отличаются между серверами: адрес сокета, ключ карты
    public var variables: [String: String]

    /// Принимать любой сертификат этого сервера, в том числе самоподписанный
    public var allowsSelfSignedCertificate: Bool

    public init(
        name: String,
        kind: Kind = .custom,
        baseURL: URL,
        headers: [String: String] = [:],
        variables: [String: String] = [:],
        allowsSelfSignedCertificate: Bool = false
    ) {
        self.name = name
        self.kind = kind
        self.baseURL = baseURL
        self.headers = headers
        self.variables = variables
        self.allowsSelfSignedCertificate = allowsSelfSignedCertificate
    }

    public static func production(_ baseURL: URL) -> ServerEnvironment {
        ServerEnvironment(name: "Production", kind: .production, baseURL: baseURL)
    }

    public static func staging(_ baseURL: URL) -> ServerEnvironment {
        ServerEnvironment(name: "Staging", kind: .staging, baseURL: baseURL)
    }

    public static func development(_ baseURL: URL) -> ServerEnvironment {
        ServerEnvironment(name: "Development", kind: .development, baseURL: baseURL)
    }
}

/// Варианты одного сервера. Если приложение работает с несколькими серверами, у каждого своя группа.
public struct EnvironmentGroup: Codable, Sendable, Identifiable, Hashable {
    public var id: String { name }

    /// Название, уникальное среди групп: `Main API`
    public var name: String

    /// Серверы. Запросы на любой из них перенаправляются на выбранный.
    public var environments: [ServerEnvironment]

    /// Другие хосты, запросы на которые тоже нужно перенаправлять. Звёздочка означает любые символы:
    /// `*.example.com`.
    public var additionalHosts: [String]

    public init(name: String, environments: [ServerEnvironment], additionalHosts: [String] = []) {
        self.name = name
        self.environments = environments
        self.additionalHosts = additionalHosts
    }
}
