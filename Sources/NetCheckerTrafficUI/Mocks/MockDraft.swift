import Foundation
import NetCheckerTrafficCore

/// Правило мока в виде, удобном для формы.
///
/// Всё, чего в форме нет (срок действия, двоичное тело), переносится в сохранённое правило без изменений.
struct MockDraft: Identifiable {
    enum Address: String, CaseIterable {
        case path = "Path"
        case pattern = "URL Pattern"
    }

    enum Outcome: String, CaseIterable {
        case respond = "Response"
        case error = "Network Error"
        case delay = "Slow Down"
        case passthrough = "Real Request"
    }

    let id: UUID
    var name: String
    var address = Address.path
    var path = ""
    var pattern = ""
    var method: HTTPMethod?
    var host = ""
    var bodyContains = ""
    var requestHeaders: [HeaderField] = []

    var outcome = Outcome.respond
    var statusCode = 200
    var body = ""
    var responseHeaders = [HeaderField(name: "Content-Type", value: "application/json")]
    var responseDelay: TimeInterval = 0
    var error = MockError.noConnection
    var delay: TimeInterval = 3

    /// Сколько раз правило сработает. `nil` — без ограничения.
    var maxUses: Int?
    var priority = 0

    /// Тело, которое нельзя показать текстом. Сохраняется, пока его не заменили.
    private(set) var binaryBody: Data?
    private let original: MockRule?

    /// Новое правило
    init() {
        id = UUID()
        name = ""
        original = nil
    }

    /// Правило, которое отвечает на запрос тем же, что ответил сервер
    init(record: TrafficRecord) {
        self.init()
        name = "\(record.method.rawValue) \(record.path)"
        path = record.path
        method = record.method
        guard let response = record.response else {
            body = "{\n  \n}"
            return
        }
        statusCode = response.statusCode
        load(body: response.body)
        // Длину и сжатие описывают исходные байты ответа, для изменённого тела они неверны
        let skipped: Set<String> = ["content-length", "content-encoding", "transfer-encoding", "connection"]
        responseHeaders = HeaderField.fields(from: response.headers.filter { !skipped.contains($0.key.lowercased()) })
    }

    /// Существующее правило
    init(rule: MockRule) {
        self.init(rule: rule, id: rule.id)
    }

    /// Копия правила, которую можно менять. Нужна для правил из кода.
    static func duplicate(of rule: MockRule) -> MockDraft {
        var draft = MockDraft(rule: rule, id: UUID())
        draft.name = "\(rule.name) copy"
        // Копия должна срабатывать раньше оригинала
        draft.priority = rule.priority + 1
        return draft
    }

    private init(rule: MockRule, id: UUID) {
        self.id = id
        original = rule
        name = rule.name
        let matching = rule.matching
        address = matching.path != nil ? .path : .pattern
        path = matching.path ?? ""
        pattern = matching.urlPattern ?? ""
        method = matching.method
        host = matching.host ?? ""
        bodyContains = matching.bodyContains ?? ""
        requestHeaders = HeaderField.fields(from: matching.headers ?? [:])
        maxUses = rule.limits?.maxActivations
        priority = rule.priority

        switch rule.action {
        case .respond(let response):
            outcome = .respond
            statusCode = response.statusCode
            responseHeaders = HeaderField.fields(from: response.headers)
            responseDelay = response.delay ?? 0
            load(body: response.body)
        case .error(let error):
            outcome = .error
            self.error = error
        case .delay(let seconds):
            outcome = .delay
            delay = seconds
        case .passthrough:
            outcome = .passthrough
        }
    }

    // MARK: - Сохранение

    /// Правило без условий подошло бы ко всем запросам приложения
    var isValid: Bool {
        !value(path).isEmpty && address == .path || !value(pattern).isEmpty && address == .pattern
            || !value(host).isEmpty
    }

    var rule: MockRule {
        let matching = MockMatching(
            urlPattern: address == .pattern ? value(pattern).nonEmpty : nil,
            method: method,
            host: value(host).nonEmpty,
            headers: HeaderField.headers(from: requestHeaders).nonEmpty,
            bodyContains: bodyContains.nonEmpty,
            path: address == .path ? value(path).nonEmpty : nil
        )
        var limits = original?.limits
        if maxUses != nil || limits != nil {
            limits = MockLimits(maxActivations: maxUses, expiresAt: limits?.expiresAt)
        }
        if limits == MockLimits() { limits = nil }

        let fallbackName = address == .path ? value(path) : value(pattern)
        return MockRule(
            id: id,
            name: value(name).nonEmpty ?? fallbackName,
            isEnabled: original?.id == id ? original?.isEnabled ?? true : true,
            priority: priority,
            matching: matching,
            action: action,
            limits: limits
        )
    }

    private var action: MockAction {
        switch outcome {
        case .respond:
            return .respond(MockResponse(
                statusCode: statusCode,
                headers: HeaderField.headers(from: responseHeaders),
                body: body.isEmpty ? binaryBody : Data(body.utf8),
                delay: responseDelay > 0 ? responseDelay : nil
            ))
        case .error: return .error(error)
        case .delay: return .delay(seconds: delay)
        case .passthrough: return .passthrough
        }
    }

    // MARK: - Тело

    /// Подставить готовый ответ
    mutating func apply(_ response: MockResponse) {
        outcome = .respond
        statusCode = response.statusCode
        responseHeaders = HeaderField.fields(from: response.headers)
        load(body: response.body)
    }

    mutating func removeBinaryBody() {
        binaryBody = nil
    }

    private mutating func load(body data: Data?) {
        binaryBody = nil
        guard let data, !data.isEmpty else {
            body = ""
            return
        }
        if let text = String(data: data, encoding: .utf8) {
            body = JSONFormatter.format(text) ?? text
        } else {
            body = ""
            binaryBody = data
        }
    }

    private func value(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension Collection {
    var nonEmpty: Self? { isEmpty ? nil : self }
}
