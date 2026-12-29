import Foundation

/// Готовые ответы для частых случаев
public enum MockPresets {
    /// 401 Unauthorized
    public static var unauthorized: MockResponse { error(401, "Unauthorized") }

    /// 403 Forbidden
    public static var forbidden: MockResponse { error(403, "Forbidden") }

    /// 404 Not Found
    public static var notFound: MockResponse { error(404, "Not Found") }

    /// 429 Too Many Requests
    public static var tooManyRequests: MockResponse {
        var response = error(429, "Too Many Requests")
        response.headers["Retry-After"] = "60"
        return response
    }

    /// 500 Internal Server Error
    public static var serverError: MockResponse { error(500, "Internal Server Error") }

    /// 503 Service Unavailable
    public static var serviceUnavailable: MockResponse { error(503, "Service Unavailable") }

    /// `[]`
    public static var emptyArray: MockResponse { .json("[]") }

    /// `{}`
    public static var emptyObject: MockResponse { .json("{}") }

    /// Ответ с ошибкой в формате `{"error": "…"}`
    public static func error(_ statusCode: Int, _ message: String) -> MockResponse {
        let body = try? JSONEncoder().encode(["error": message])
        return MockResponse(statusCode: statusCode, headers: ["Content-Type": "application/json"], body: body)
    }
}
