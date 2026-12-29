import Foundation

/// Заголовки, которые обычно содержат секреты
public enum HeaderFormatter {
    /// Имена таких заголовков в нижнем регистре
    public static let sensitiveHeaders: Set<String> = [
        "authorization", "cookie", "set-cookie", "x-api-key", "x-auth-token", "proxy-authorization",
        "x-csrf-token", "x-xsrf-token"
    ]

    /// Заменить значения таких заголовков на `***`
    public static func redact(_ headers: [String: String]) -> [String: String] {
        var result = headers
        for key in headers.keys where sensitiveHeaders.contains(key.lowercased()) {
            result[key] = "***"
        }
        return result
    }
}
