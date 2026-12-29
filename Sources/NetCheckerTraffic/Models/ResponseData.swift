import Foundation

/// Данные HTTP-ответа
public struct ResponseData: Codable, Sendable, Hashable {
    /// HTTP статус-код
    public var statusCode: Int

    /// Категория статуса
    public var statusCategory: StatusCategory

    /// Заголовки ответа
    public var headers: [String: String]

    /// Тело ответа
    public var body: Data?

    /// Размер тела в байтах
    public var bodySize: Int64

    /// Тип контента
    public var contentType: ContentType?

    /// MIME-тип
    public var mimeType: String?

    /// Ответ из кэша
    public var isFromCache: Bool

    /// Cookies из ответа (Set-Cookie)
    public var cookies: [HTTPCookieData]

    /// URL после редиректов
    public var finalURL: URL?

    // MARK: - Initialization

    public init(
        statusCode: Int,
        headers: [String: String] = [:],
        body: Data? = nil,
        mimeType: String? = nil,
        isFromCache: Bool = false,
        cookies: [HTTPCookieData] = [],
        finalURL: URL? = nil
    ) {
        self.statusCode = statusCode
        self.statusCategory = StatusCategory(statusCode: statusCode)
        self.headers = headers
        self.body = body
        self.bodySize = Int64(body?.count ?? 0)
        self.contentType = ContentType(headers: headers)
        self.mimeType = mimeType ?? headers["Content-Type"]
        self.isFromCache = isFromCache
        self.cookies = cookies
        self.finalURL = finalURL
    }

    /// Создать из HTTPURLResponse
    public init(from response: HTTPURLResponse, body: Data?, isFromCache: Bool = false) {
        self.statusCode = response.statusCode
        self.statusCategory = StatusCategory(statusCode: response.statusCode)

        // Extract headers
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let keyStr = key as? String, let valueStr = value as? String {
                headers[keyStr] = valueStr
            }
        }
        self.headers = headers

        self.body = body
        self.bodySize = Int64(body?.count ?? 0)
        self.contentType = ContentType(mimeType: response.mimeType)
        self.mimeType = response.mimeType
        self.isFromCache = isFromCache
        self.finalURL = response.url

        // Extract cookies from Set-Cookie headers
        if let url = response.url {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
            self.cookies = cookies.map { HTTPCookieData(from: $0) }
        } else {
            self.cookies = []
        }
    }

    // MARK: - Computed Properties

    /// Название статуса: `Not Found`
    public var statusMessage: String {
        // Система называет 200 словами «no error»
        statusCode == 200 ? "OK" : HTTPURLResponse.localizedString(forStatusCode: statusCode).capitalized
    }

    /// Тело как строка (UTF-8)
    public var bodyString: String? {
        guard let body = body else { return nil }
        return String(data: body, encoding: .utf8)
    }

    /// Является ли ответ ошибкой
    public var isError: Bool {
        statusCategory.isError
    }
}

// MARK: - Redirect Hop

public struct RedirectHop: Codable, Sendable, Hashable, Identifiable {
    public var id: String { "\(fromURL.absoluteString)-\(toURL.absoluteString)" }

    /// Исходный URL
    public var fromURL: URL

    /// Целевой URL
    public var toURL: URL

    /// Статус-код редиректа
    public var statusCode: Int

    /// Заголовки ответа редиректа
    public var headers: [String: String]

    /// Временная метка
    public var timestamp: Date

    public init(
        fromURL: URL,
        toURL: URL,
        statusCode: Int,
        headers: [String: String] = [:],
        timestamp: Date = Date()
    ) {
        self.fromURL = fromURL
        self.toURL = toURL
        self.statusCode = statusCode
        self.headers = headers
        self.timestamp = timestamp
    }
}
