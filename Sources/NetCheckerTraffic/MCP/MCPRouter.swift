import Foundation

/// Роутер MCP-запросов — маршрутизирует HTTP-запросы к обработчикам
@MainActor
final class MCPRouter {

    /// JSON-декодер с ISO8601 датами (поддерживает формат с миллисекундами и без)
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let str = try container.decode(String.self)
            let withMs = ISO8601DateFormatter()
            withMs.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withMs.date(from: str) { return date }
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            if let date = plain.date(from: str) { return date }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected ISO8601 date, got: \(str)"
            )
        }
        return d
    }()

    // MARK: - Роутинг

    /// Обработать входящий запрос
    func handle(_ request: MCPHTTPRequest) async -> MCPHTTPResponse {
        // Роутинг по path + method (cleanPath убирает query string)
        let path = request.cleanPath
        switch (request.method, path) {
        case ("POST", "/log"):
            return handleLogEntry(request)

        case ("POST", "/log/batch"):
            return handleBatchLog(request)

        case ("POST", "/flow/start"):
            return handleFlowStart(request)

        case ("POST", "/flow/end"):
            return handleFlowEnd(request)

        case ("GET", "/status"):
            return handleStatus()

        case ("GET", "/flows"):
            return handleListFlows()

        case ("GET", "/records"):
            return handleListRecords(request)

        case ("DELETE", "/records"):
            return handleClearRecords()

        case ("GET", _) where path.hasPrefix("/records/"):
            let id = String(path.dropFirst("/records/".count))
            return handleGetRecord(id: id)

        case ("POST", "/execute"):
            return await handleExecute(request)

        case ("GET", "/triggers"):
            return handleListTriggers()

        case ("POST", "/trigger"):
            return await handleTrigger(request)

        case ("GET", "/"):
            return handleRoot()

        default:
            return .error("Not found: \(request.method) \(path)", statusCode: 404)
        }
    }

    // MARK: - Обработчики

    /// Обработка одной записи
    private func handleLogEntry(_ request: MCPHTTPRequest) -> MCPHTTPResponse {
        guard let body = request.body else {
            return .error("Request body is required")
        }

        let entry: MCPLogEntry
        do {
            entry = try decoder.decode(MCPLogEntry.self, from: body)
        } catch {
            return .error("Invalid JSON: \(error.localizedDescription)")
        }

        // Валидация ожиданий
        let validatedEntry = MCPSchemaValidator.validate(entry)

        // Трекинг потока
        if let flowContext = validatedEntry.flowContext {
            MCPFlowTracker.shared.addEntry(
                flowId: flowContext.flowId,
                entry: validatedEntry
            )
        }

        // Конвертация в TrafficRecord и сохранение
        let record = MCPRecordMapper.record(from: validatedEntry)
        TrafficStore.shared.add(record)

        return .json([
            "status": "ok",
            "recordId": record.id.uuidString,
            "violations": validatedEntry.expectations?.violations?.count ?? 0
        ])
    }

    /// Обработка пачки записей
    private func handleBatchLog(_ request: MCPHTTPRequest) -> MCPHTTPResponse {
        guard let body = request.body else {
            return .error("Request body is required")
        }

        let entries: [MCPLogEntry]
        do {
            entries = try decoder.decode([MCPLogEntry].self, from: body)
        } catch {
            return .error("Invalid JSON: \(error.localizedDescription)")
        }

        var recordIds: [String] = []
        var totalViolations = 0

        for entry in entries {
            let validatedEntry = MCPSchemaValidator.validate(entry)

            if let flowContext = validatedEntry.flowContext {
                MCPFlowTracker.shared.addEntry(
                    flowId: flowContext.flowId,
                    entry: validatedEntry
                )
            }

            let record = MCPRecordMapper.record(from: validatedEntry)
            TrafficStore.shared.add(record)
            recordIds.append(record.id.uuidString)
            totalViolations += validatedEntry.expectations?.violations?.count ?? 0
        }

        return .json([
            "status": "ok",
            "count": entries.count,
            "recordIds": recordIds,
            "totalViolations": totalViolations
        ])
    }

    /// Начать новый поток
    private func handleFlowStart(_ request: MCPHTTPRequest) -> MCPHTTPResponse {
        guard let body = request.body else {
            return .error("Request body is required")
        }

        struct FlowStartRequest: Decodable {
            let flowId: String
            let flowName: String
            let flowDescription: String?
            let source: MCPSourceInfo
        }

        let req: FlowStartRequest
        do {
            req = try decoder.decode(FlowStartRequest.self, from: body)
        } catch {
            return .error("Invalid JSON: \(error.localizedDescription)")
        }

        let flowUUID = UUID(uuidString: req.flowId) ?? UUID.deterministicUUID(from: req.flowId)
        MCPFlowTracker.shared.startFlow(
            id: flowUUID,
            name: req.flowName,
            description: req.flowDescription,
            source: req.source
        )

        return .json([
            "status": "ok",
            "flowId": flowUUID.uuidString
        ])
    }

    /// Завершить поток
    private func handleFlowEnd(_ request: MCPHTTPRequest) -> MCPHTTPResponse {
        guard let body = request.body else {
            return .error("Request body is required")
        }

        struct FlowEndRequest: Decodable {
            let flowId: String
            let status: String?
        }

        let req: FlowEndRequest
        do {
            req = try decoder.decode(FlowEndRequest.self, from: body)
        } catch {
            return .error("Invalid JSON: \(error.localizedDescription)")
        }

        let flowUUID = UUID(uuidString: req.flowId) ?? UUID.deterministicUUID(from: req.flowId)
        guard let flow = MCPFlowTracker.shared.endFlow(id: flowUUID) else {
            return .error("Flow not found: \(req.flowId)", statusCode: 404)
        }

        return .json([
            "status": "ok",
            "flowId": flow.id.uuidString,
            "entriesCount": flow.entries.count,
            "violations": flow.violations.count
        ])
    }

    /// Статус сервера
    private func handleStatus() -> MCPHTTPResponse {
        let tracker = MCPFlowTracker.shared
        let store = TrafficStore.shared

        return .json([
            "running": true,
            "totalRecords": store.count,
            "activeFlows": tracker.activeFlows.count,
            "completedFlows": tracker.completedFlows.count
        ])
    }

    /// Список потоков
    private func handleListFlows() -> MCPHTTPResponse {
        let tracker = MCPFlowTracker.shared

        let flows: [[String: Any]] = (tracker.activeFlows + tracker.completedFlows).map { flow in
            [
                "id": flow.id.uuidString,
                "name": flow.name,
                "status": flow.status.rawValue,
                "entriesCount": flow.entries.count,
                "violations": flow.violations.count
            ]
        }

        return .json(["flows": flows])
    }

    /// Список записей трафика (для AI-инструментов)
    private func handleListRecords(_ request: MCPHTTPRequest) -> MCPHTTPResponse {
        let store = TrafficStore.shared

        // Параметры: ?limit=50&filter=mcp / all / errors
        let limit = min(max(request.queryInt("limit") ?? 50, 1), 200)
        let filter = request.queryString("filter") ?? "all"

        var condition = TrafficFilter()
        condition.onlyMCP = filter == "mcp"
        condition.onlyErrors = filter == "errors"

        let records = store.records(matching: condition).suffix(limit).map { MCPRecordMapper.summary(of: $0) }
        return .json([
            "total": store.count,
            "returned": records.count,
            "filter": filter,
            "records": records
        ])
    }

    /// Детали одной записи по ID
    private func handleGetRecord(id: String) -> MCPHTTPResponse {
        guard let uuid = UUID(uuidString: id),
              let record = TrafficStore.shared.record(for: uuid) else {
            return .error("Record not found: \(id)", statusCode: 404)
        }
        return .json(["record": MCPRecordMapper.details(of: record)])
    }

    /// Очистить все записи
    private func handleClearRecords() -> MCPHTTPResponse {
        let count = TrafficStore.shared.count
        TrafficStore.shared.clear()
        return .json(["status": "ok", "cleared": count])
    }

    /// Корневой эндпоинт
    private func handleRoot() -> MCPHTTPResponse {
        .json([
            "service": "NetChecker MCP Server",
            "version": "1.0",
            "endpoints": [
                "POST /log",
                "POST /log/batch",
                "POST /flow/start",
                "POST /flow/end",
                "POST /execute",
                "POST /trigger",
                "GET /status",
                "GET /flows",
                "GET /records",
                "GET /records/{id}",
                "GET /triggers",
                "DELETE /records"
            ]
        ])
    }

    // MARK: - Execute: AI отправляет HTTP-запрос через iOS

    /// Выполнить HTTP-запрос через URLSession iOS-устройства
    private func handleExecute(_ request: MCPHTTPRequest) async -> MCPHTTPResponse {
        guard let body = request.body else {
            return .error("Request body is required")
        }

        struct ExecuteRequest: Decodable {
            let url: String
            let method: String?
            let headers: [String: String]?
            let body: String?
            let timeoutSeconds: Double?
        }

        let req: ExecuteRequest
        do {
            req = try decoder.decode(ExecuteRequest.self, from: body)
        } catch {
            return .error("Invalid JSON: \(error.localizedDescription)")
        }

        guard let url = URL(string: req.url), ["http", "https"].contains(url.scheme?.lowercased()) else {
            return .error("Invalid URL: \(req.url)")
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = (req.method ?? "GET").uppercased()
        urlRequest.timeoutInterval = req.timeoutSeconds ?? 30
        if let headers = req.headers {
            for (key, value) in headers {
                urlRequest.setValue(value, forHTTPHeaderField: key)
            }
        }
        if let bodyStr = req.body {
            urlRequest.httpBody = bodyStr.data(using: .utf8)
        }

        let start = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: urlRequest)
            let duration = Date().timeIntervalSince(start)

            guard let httpResponse = response as? HTTPURLResponse else {
                return .error("Not an HTTP response")
            }

            var result: [String: Any] = [
                "statusCode": httpResponse.statusCode,
                "duration": round(duration * 1000) / 1000,
                "headers": Dictionary(
                    httpResponse.allHeaderFields.map { ("\($0.key)", "\($0.value)") },
                    uniquingKeysWith: { first, _ in first }
                ),
                "bodySize": data.count
            ]

            // Тело ответа — текст или base64
            if let text = String(data: data, encoding: .utf8) {
                // Обрезать до 100KB для MCP-транспорта
                if text.count > 100_000 {
                    result["body"] = String(text.prefix(100_000)) + "\n... (truncated)"
                } else {
                    result["body"] = text
                }
            } else {
                result["body"] = "(binary \(data.count) bytes)"
            }

            return .json(["status": "ok", "response": result])

        } catch {
            let duration = Date().timeIntervalSince(start)
            return .json([
                "status": "error",
                "error": error.localizedDescription,
                "duration": round(duration * 1000) / 1000
            ])
        }
    }

    // MARK: - Triggers: AI управляет действиями приложения

    /// Список доступных триггеров
    private func handleListTriggers() -> MCPHTTPResponse {
        let triggers = MCPActionRegistry.shared.allActions.map { action -> [String: Any] in
            var item: [String: Any] = [
                "tag": action.tag,
                "name": action.name,
                "description": action.actionDescription
            ]
            if !action.parameterNames.isEmpty {
                item["parameters"] = action.parameterNames
            }
            return item
        }
        return .json(["triggers": triggers, "count": triggers.count])
    }

    /// Выполнить триггер по тегу
    private func handleTrigger(_ request: MCPHTTPRequest) async -> MCPHTTPResponse {
        guard let body = request.body else {
            return .error("Request body is required")
        }

        struct TriggerRequest: Decodable {
            let tag: String
            let params: [String: String]?
        }

        let req: TriggerRequest
        do {
            req = try decoder.decode(TriggerRequest.self, from: body)
        } catch {
            return .error("Invalid JSON: \(error.localizedDescription)")
        }

        guard let action = MCPActionRegistry.shared.action(for: req.tag) else {
            let available = MCPActionRegistry.shared.allActions.map(\.tag)
            return .error("Unknown trigger: '\(req.tag)'. Available: \(available.joined(separator: ", "))", statusCode: 404)
        }

        do {
            let result = try await action.execute(params: req.params ?? [:])
            return .json([
                "status": "ok",
                "tag": req.tag,
                "result": result
            ])
        } catch {
            return .json([
                "status": "error",
                "tag": req.tag,
                "error": error.localizedDescription
            ])
        }
    }
}
