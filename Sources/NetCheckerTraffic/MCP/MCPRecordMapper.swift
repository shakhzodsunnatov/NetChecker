import Foundation

/// Переводит записи NetChecker в JSON для AI-инструментов, а записи инструментов — в строки списка запросов
enum MCPRecordMapper {
    // MARK: - Сериализация TrafficRecord

    /// Краткое представление записи для списка
    static func summary(of r: TrafficRecord) -> [String: Any] {
        var item: [String: Any] = [
            "id": r.id.uuidString,
            "timestamp": ISO8601DateFormatter().string(from: r.timestamp),
            "url": r.request.url.absoluteString,
            "method": r.request.method.rawValue,
            "duration": r.duration
        ]
        if let resp = r.response {
            item["statusCode"] = resp.statusCode
        }
        switch r.state {
        case .completed: item["state"] = "completed"
        case .failed(let e): item["state"] = "failed"; item["error"] = e.localizedDescription
        case .pending: item["state"] = "pending"
        case .cancelled: item["state"] = "cancelled"
        }
        if let mock = r.metadata.mockName { item["mock"] = mock }
        if let environment = r.metadata.environmentName { item["environment"] = environment }
        if let mcp = r.metadata.mcpSource {
            item["mcpTool"] = mcp.toolName
        }
        if !r.metadata.tags.isEmpty {
            item["tags"] = r.metadata.tags
        }
        return item
    }

    /// Детальное представление записи
    static func details(of r: TrafficRecord) -> [String: Any] {
        var item = summary(of: r)
        item["requestHeaders"] = r.request.headers
        if let body = r.request.body,
           let text = String(data: body, encoding: .utf8) {
            item["requestBody"] = text
        }
        if let resp = r.response {
            item["responseHeaders"] = resp.headers
            if let body = resp.body,
               let text = String(data: body, encoding: .utf8) {
                item["responseBody"] = text
            }
        }
        return item
    }

    // MARK: - Конвертация MCPLogEntry → TrafficRecord

    /// Адрес записи без настоящего URL. Название инструмента и пути приходят извне и могут содержать
    /// любые символы, поэтому кодируются.
    private static func mcpURL(_ entry: MCPLogEntry, _ path: String) -> URL {
        func encode(_ text: String, allowing extra: String) -> String {
            let allowed = CharacterSet.urlUnreservedASCII.union(CharacterSet(charactersIn: extra))
            return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "unknown"
        }
        let address = "mcp://\(encode(entry.source.toolName, allowing: ""))/\(encode(path, allowing: "/"))"
        return URL(string: address) ?? URL(fileURLWithPath: "/mcp")
    }

    /// Конвертировать MCP-запись в TrafficRecord для TrafficStore
    static func record(from entry: MCPLogEntry) -> TrafficRecord {
        let request: RequestData
        let response: ResponseData?
        let duration: TimeInterval

        switch entry.payload {
        case .networkCall(let net):
            let url = URL(string: net.url) ?? mcpURL(entry, "unknown")
            request = RequestData(
                url: url,
                method: HTTPMethod(rawValue: net.method.uppercased()) ?? .get,
                headers: net.requestHeaders ?? [:],
                body: net.requestBody?.data(using: .utf8)
            )
            if let statusCode = net.statusCode {
                response = ResponseData(
                    statusCode: statusCode,
                    headers: net.responseHeaders ?? [:],
                    body: net.responseBody?.data(using: .utf8)
                )
            } else {
                response = nil
            }
            duration = net.duration ?? 0

        case .fileOperation(let file):
            let url = mcpURL(entry, "file/\(file.operation)")
            request = RequestData(
                url: url,
                method: file.operation == "read" ? .get : .post,
                headers: ["X-MCP-FilePath": file.filePath],
                body: file.contentPreview?.data(using: .utf8)
            )
            response = ResponseData(
                statusCode: 200,
                headers: [:],
                body: "Lines: \(file.lineCount ?? 0), Size: \(file.sizeBytes ?? 0)".data(using: .utf8)
            )
            duration = 0

        case .commandResult(let cmd):
            let url = mcpURL(entry, "command")
            request = RequestData(
                url: url,
                method: .post,
                headers: ["X-MCP-Command": cmd.command],
                body: cmd.command.data(using: .utf8)
            )
            let exitCode = cmd.exitCode ?? 0
            response = ResponseData(
                statusCode: exitCode == 0 ? 200 : 500,
                headers: ["X-Exit-Code": "\(exitCode)"],
                body: (cmd.stdout ?? cmd.stderr ?? "").data(using: .utf8)
            )
            duration = cmd.duration ?? 0

        case .testResult(let test):
            let url = mcpURL(entry, "test/\(test.testName)")
            request = RequestData(
                url: url,
                method: .get,
                headers: ["X-MCP-TestSuite": test.testSuite ?? ""],
                body: nil
            )
            response = ResponseData(
                statusCode: test.passed ? 200 : 500,
                headers: ["X-Test-Passed": "\(test.passed)"],
                body: test.errorMessage?.data(using: .utf8)
            )
            duration = test.duration ?? 0

        case .raw(let text):
            let url = mcpURL(entry, "raw")
            request = RequestData(
                url: url,
                method: .post,
                headers: [:],
                body: text.data(using: .utf8)
            )
            response = nil
            duration = 0
        }

        // Собираем теги
        var tags = entry.tags
        tags.append("mcp")
        tags.append(entry.operationType.rawValue)
        tags.append(entry.source.toolName)
        if let violations = entry.expectations?.violations {
            for v in violations {
                tags.append("violation:\(v.field)")
            }
        }

        let state: TrafficRecordState
        if let violations = entry.expectations?.violations, !violations.isEmpty,
           violations.contains(where: { $0.severity >= .error }) {
            state = .failed(TrafficError(
                code: -1,
                domain: "mcp.violation",
                localizedDescription: "Schema violations detected"
            ))
        } else {
            state = .completed
        }

        var metadata = TrafficMetadata(from: request.url)
        metadata.tags = tags
        metadata.mcpSource = entry.source

        return TrafficRecord(
            id: entry.id,
            timestamp: entry.timestamp,
            duration: duration,
            state: state,
            request: request,
            response: response,
            metadata: metadata
        )
    }
}

private extension CharacterSet {
    /// Символы, которые в любой части URL можно оставить как есть
    static let urlUnreservedASCII = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )
}
