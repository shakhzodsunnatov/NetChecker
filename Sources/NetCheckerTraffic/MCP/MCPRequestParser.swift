import Foundation

/// Распарсенный HTTP-запрос от MCP-клиента
struct MCPHTTPRequest: Sendable {
    /// HTTP-метод
    let method: String

    /// Путь запроса
    let path: String

    /// Заголовки, имена в нижнем регистре
    let headers: [String: String]

    /// Тело запроса
    let body: Data?

    /// Путь без query string
    var cleanPath: String {
        path.components(separatedBy: "?").first ?? path
    }

    /// Query-параметры
    private var queryParams: [String: String] {
        guard let query = path.components(separatedBy: "?").dropFirst().first else { return [:] }
        var params: [String: String] = [:]
        for pair in query.components(separatedBy: "&") {
            let kv = pair.components(separatedBy: "=")
            if kv.count == 2 {
                params[kv[0]] = kv[1].removingPercentEncoding ?? kv[1]
            }
        }
        return params
    }

    func queryString(_ key: String) -> String? { queryParams[key] }
    func queryInt(_ key: String) -> Int? { queryParams[key].flatMap { Int($0) } }
}

/// HTTP-ответ для MCP-клиента
struct MCPHTTPResponse: Sendable {
    let statusCode: Int
    let statusText: String
    let headers: [String: String]
    let body: Data?

    /// Сериализовать в HTTP/1.1 формат
    func serialize() -> Data {
        var response = "HTTP/1.1 \(statusCode) \(statusText)\r\n"

        var allHeaders = headers
        if let body = body {
            allHeaders["Content-Length"] = "\(body.count)"
        } else {
            allHeaders["Content-Length"] = "0"
        }
        allHeaders["Connection"] = "close"

        for (key, value) in allHeaders {
            response += "\(key): \(value)\r\n"
        }
        response += "\r\n"

        var data = Data(response.utf8)
        if let body = body {
            data.append(body)
        }
        return data
    }

    // MARK: - Фабрики

    /// JSON-ответ
    static func json(_ object: Any, statusCode: Int = 200) -> MCPHTTPResponse {
        let body = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.sortedKeys]
        )
        return MCPHTTPResponse(
            statusCode: statusCode,
            statusText: statusText(for: statusCode),
            headers: ["Content-Type": "application/json"],
            body: body
        )
    }

    /// Ошибка
    static func error(_ message: String, statusCode: Int = 400) -> MCPHTTPResponse {
        json(["error": message], statusCode: statusCode)
    }

    private static func statusText(for code: Int) -> String {
        switch code {
        case 200: return "OK"
        case 201: return "Created"
        case 204: return "No Content"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 411: return "Length Required"
        case 413: return "Payload Too Large"
        case 500: return "Internal Server Error"
        default: return "Unknown"
        }
    }
}

/// Парсер HTTP-запросов из байтов TCP-соединения
enum MCPRequestParser {
    enum Result {
        case complete(MCPHTTPRequest)
        /// Пришла только часть запроса, нужно ждать следующие байты
        case incomplete
        /// Запрос не разобрать, соединение нужно закрыть с этим ответом
        case invalid(MCPHTTPResponse)
    }

    private static let maxHeaderSize = 64 * 1024
    private static let separator = Data("\r\n\r\n".utf8)

    /// Разобрать всё, что уже пришло по соединению
    static func parse(_ data: Data, maxBodySize: Int = 5 * 1024 * 1024) -> Result {
        guard let separatorRange = data.range(of: separator) else {
            return data.count > maxHeaderSize ? .invalid(.error("Headers are too large")) : .incomplete
        }
        guard let head = String(data: data[..<separatorRange.lowerBound], encoding: .utf8) else {
            return .invalid(.error("Malformed HTTP request"))
        }

        let lines = head.components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        guard requestLine.count == 3, requestLine[2].hasPrefix("HTTP/") else {
            return .invalid(.error("Malformed HTTP request"))
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[line[..<colon].lowercased()] = value
        }

        guard headers["transfer-encoding"] == nil else {
            return .invalid(.error("Chunked bodies are not supported, send Content-Length", statusCode: 411))
        }
        let length = headers["content-length"].map { Int($0) ?? -1 } ?? 0
        guard length >= 0 else { return .invalid(.error("Invalid Content-Length")) }
        guard length <= maxBodySize else {
            return .invalid(.error("Payload too large (max \(maxBodySize) bytes)", statusCode: 413))
        }

        let received = data[separatorRange.upperBound...]
        guard received.count >= length else { return .incomplete }
        return .complete(MCPHTTPRequest(
            method: requestLine[0].uppercased(),
            path: String(requestLine[1]),
            headers: headers,
            body: length > 0 ? Data(received.prefix(length)) : nil
        ))
    }
}
