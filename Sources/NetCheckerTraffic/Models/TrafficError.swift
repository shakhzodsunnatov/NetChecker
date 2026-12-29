import Foundation

/// Ошибка запроса, на который сервер не ответил
public struct TrafficError: Codable, Sendable, Hashable {
    /// Код ошибки (для `NSURLErrorDomain` — код `URLError`)
    public let code: Int

    /// Домен ошибки
    public let domain: String

    /// Описание от системы
    public let localizedDescription: String

    public init(code: Int, domain: String, localizedDescription: String) {
        self.code = code
        self.domain = domain
        self.localizedDescription = localizedDescription
    }

    public init(from error: Error) {
        let error = error as NSError
        self.init(code: error.code, domain: error.domain, localizedDescription: error.localizedDescription)
    }

    /// Причина ошибки
    public var category: ErrorCategory {
        ErrorCategory(code: code, domain: domain)
    }
}

/// Причина, по которой сервер не ответил
public enum ErrorCategory: Sendable {
    case timeout
    case noConnection
    case dnsFailure
    case sslError
    case cancelled
    case serverUnreachable
    case other

    init(code: Int, domain: String) {
        guard domain == NSURLErrorDomain else {
            self = .other
            return
        }
        switch URLError.Code(rawValue: code) {
        case .timedOut:
            self = .timeout
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            self = .noConnection
        case .cannotFindHost, .dnsLookupFailed:
            self = .dnsFailure
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
             .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection:
            self = .sslError
        case .cancelled:
            self = .cancelled
        case .cannotConnectToHost:
            self = .serverUnreachable
        default:
            self = .other
        }
    }

    public var displayName: String {
        switch self {
        case .timeout: return "Timeout"
        case .noConnection: return "No Connection"
        case .dnsFailure: return "Host Not Found"
        case .sslError: return "Certificate Error"
        case .cancelled: return "Cancelled"
        case .serverUnreachable: return "Server Unreachable"
        case .other: return "Error"
        }
    }
}
