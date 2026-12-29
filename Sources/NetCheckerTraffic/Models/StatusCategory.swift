import Foundation

/// Категория HTTP статус-кода
public enum StatusCategory: String, Codable, Sendable, CaseIterable {
    case informational  // 1xx
    case success        // 2xx
    case redirect       // 3xx
    case clientError    // 4xx
    case serverError    // 5xx
    case unknown

    /// Создать из статус-кода
    public init(statusCode: Int) {
        switch statusCode {
        case 100..<200: self = .informational
        case 200..<300: self = .success
        case 300..<400: self = .redirect
        case 400..<500: self = .clientError
        case 500..<600: self = .serverError
        default: self = .unknown
        }
    }

    /// Коды категории: `2xx`
    public var shortName: String {
        switch self {
        case .informational: return "1xx"
        case .success: return "2xx"
        case .redirect: return "3xx"
        case .clientError: return "4xx"
        case .serverError: return "5xx"
        case .unknown: return "Other"
        }
    }

    /// Является ли категория ошибкой
    public var isError: Bool {
        self == .clientError || self == .serverError
    }
}
