import Foundation
import NetCheckerTrafficCore

/// Запрос, который редактируют перед повторной отправкой
struct RequestDraft {
    enum Problem: LocalizedError, Equatable {
        case invalidURL

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Enter a full address that starts with http:// or https://"
            }
        }
    }

    var method: HTTPMethod
    var url: String
    var headers: [HeaderField]
    var body: String

    /// Тело, которое нельзя показать текстом. Отправляется без изменений, пока его не заменили.
    private(set) var binaryBody: Data?
    private let timeout: TimeInterval

    init(record: TrafficRecord) {
        method = record.method
        url = record.url.absoluteString
        // Длину тела считает URLSession: со старым значением сервер обрезал бы изменённое тело
        headers = HeaderField.fields(from: record.request.headers.filter { $0.key.lowercased() != "content-length" })
        timeout = record.request.timeoutInterval

        if let data = record.request.body, !data.isEmpty {
            if let text = String(data: data, encoding: .utf8) {
                body = JSONFormatter.format(text) ?? text
            } else {
                body = ""
                binaryBody = data
            }
        } else {
            body = ""
        }
    }

    func request() throws -> URLRequest {
        let address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil else {
            throw Problem.invalidURL
        }
        var request = URLRequest(url: url, timeoutInterval: timeout > 0 ? timeout : 60)
        request.httpMethod = method.rawValue
        for (name, value) in HeaderField.headers(from: headers) { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = body.isEmpty ? binaryBody : Data(body.utf8)
        return request
    }

    mutating func removeBinaryBody() {
        binaryBody = nil
    }
}
