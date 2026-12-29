import Foundation

/// HTTP-методы для сетевых запросов
public enum HTTPMethod: String, Codable, Sendable, CaseIterable, Hashable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
    case patch = "PATCH"
    case head = "HEAD"
    case options = "OPTIONS"
    case trace = "TRACE"
    case connect = "CONNECT"

    /// Создать из строки в любом регистре
    public init?(rawValue: String) {
        let name = rawValue.uppercased()
        guard let method = Self.allCases.first(where: { $0.rawValue == name }) else { return nil }
        self = method
    }

    /// Создать из URLRequest
    public init(from request: URLRequest) {
        self = request.httpMethod.flatMap(HTTPMethod.init(rawValue:)) ?? .get
    }
}
