import Foundation

/// Условия, под которые должен подойти запрос. Пустые условия не проверяются.
public struct MockMatching: Codable, Sendable, Hashable {
    /// Шаблон адреса.
    ///
    /// Без `*` — часть адреса: `/api/v1/users`. Со `*` звёздочка означает любые символы: `*/users/*/avatar`,
    /// а остальное читается как регулярное выражение, поэтому работают и группы: `*/api/(?!auth)*`.
    /// Точка — это просто точка. Регистр не важен.
    public var urlPattern: String?

    /// Путь целиком: `/v1/users`. Хост и параметры могут быть любыми, поэтому правило работает на всех серверах.
    public var path: String?

    /// Метод
    public var method: HTTPMethod?

    /// Хост целиком
    public var host: String?

    /// Заголовки, которые должны быть в запросе. Регистр имён не важен.
    public var headers: [String: String]?

    /// Текст, который должен быть в теле запроса
    public var bodyContains: String?

    public init(
        urlPattern: String? = nil,
        method: HTTPMethod? = nil,
        host: String? = nil,
        headers: [String: String]? = nil,
        bodyContains: String? = nil,
        path: String? = nil
    ) {
        self.urlPattern = urlPattern
        self.path = path
        self.method = method
        self.host = host
        self.headers = headers
        self.bodyContains = bodyContains
    }

    /// Запросы по шаблону адреса
    public static func url(_ pattern: String, method: HTTPMethod? = nil) -> MockMatching {
        MockMatching(urlPattern: pattern, method: method)
    }

    /// Подходит ли запрос
    public func matches(request: URLRequest) -> Bool {
        matches(request, pattern: urlPattern.map(MockURLPattern.init))
    }

    func matches(_ request: URLRequest, pattern: MockURLPattern?) -> Bool {
        if let method, HTTPMethod(from: request) != method { return false }
        if let host, request.url?.host?.caseInsensitiveCompare(host) != .orderedSame { return false }
        if let path, request.url?.path != path { return false }
        if let pattern, !pattern.matches(request.url?.absoluteString ?? "") { return false }
        if let headers, headers.contains(where: { request.value(forHTTPHeaderField: $0.key) != $0.value }) {
            return false
        }
        if let bodyContains, !bodyContains.isEmpty {
            let body = request.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? ""
            return body.contains(bodyContains)
        }
        return true
    }
}

/// Разобранный шаблон адреса. Разбирается один раз при изменении правил, а не на каждый запрос.
struct MockURLPattern: Sendable {
    private enum Kind: Sendable {
        case text(String)
        case expression(NSRegularExpression)
    }

    private let kind: Kind

    init(_ pattern: String) {
        guard pattern.contains("*") else {
            kind = .text(pattern)
            return
        }
        // «?» перед «имя=» начинает параметры адреса, а не делает предыдущий символ необязательным
        let query = pattern.replacingOccurrences(
            of: #"(?<!\()\?(?=[\w\-\[\]%.]+=)"#, with: #"\\?"#, options: .regularExpression
        )
        let source = query.replacingOccurrences(of: ".", with: "\\.").replacingOccurrences(of: "*", with: ".*")
        if let expression = try? NSRegularExpression(pattern: source, options: .caseInsensitive) {
            kind = .expression(expression)
            return
        }
        // Шаблон не читается как регулярное выражение: особой остаётся только звёздочка
        let literal = pattern.components(separatedBy: "*")
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: ".*")
        let expression = try? NSRegularExpression(pattern: literal, options: .caseInsensitive)
        kind = expression.map(Kind.expression) ?? .text(pattern)
    }

    func matches(_ url: String) -> Bool {
        switch kind {
        case .text(let text):
            return text.isEmpty || url.range(of: text, options: .caseInsensitive) != nil
        case .expression(let expression):
            return expression.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
        }
    }
}
