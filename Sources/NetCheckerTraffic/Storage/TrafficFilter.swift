import Foundation

/// Условия отбора записей. Запись должна подойти под все заданные условия.
public struct TrafficFilter: Sendable, Equatable {
    /// Текст в адресе, заголовках или телах запроса и ответа
    public var searchText = ""

    /// Методы. Пустой набор — любые.
    public var methods: Set<HTTPMethod> = []

    /// Категории статус-кодов. Пустой набор — любые.
    public var statusCategories: Set<StatusCategory> = []

    /// Типы ответа. Пустой набор — любые.
    public var contentTypes: Set<ContentTypeFilter> = []

    /// Хосты. Пустой набор — любые.
    public var hosts: Set<String> = []

    /// Только сетевые ошибки и ответы 4xx/5xx
    public var onlyErrors = false

    /// Только ответы и ошибки из моков
    public var onlyMocked = false

    /// Только записи от AI-инструментов
    public var onlyMCP = false

    /// Только запросы не быстрее этого времени
    public var minDuration: TimeInterval?

    public init() {}

    /// Записи, подходящие под фильтр, в исходном порядке
    public func apply(to records: [TrafficRecord]) -> [TrafficRecord] {
        self == TrafficFilter() ? records : records.filter(matches)
    }

    /// Подходит ли запись
    public func matches(_ record: TrafficRecord) -> Bool {
        // Поиск по телам дороже всего, поэтому он последний
        (!onlyErrors || record.isError)
            && (!onlyMocked || record.isMocked)
            && (!onlyMCP || record.metadata.mcpSource != nil)
            && (minDuration.map { record.duration >= $0 } ?? true)
            && (methods.isEmpty || methods.contains(record.method))
            && (hosts.isEmpty || hosts.contains(record.host))
            && (statusCategories.isEmpty || record.statusCategory.map(statusCategories.contains) ?? false)
            && (contentTypes.isEmpty || matchesContentType(record))
            && matchesSearch(record)
    }

    private func matchesContentType(_ record: TrafficRecord) -> Bool {
        guard let type = record.response?.contentType else { return false }
        return contentTypes.contains { $0.matches(type) }
    }

    private func matchesSearch(_ record: TrafficRecord) -> Bool {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return true }

        func contains(_ string: String?) -> Bool {
            string?.range(of: text, options: .caseInsensitive) != nil
        }
        func contains(_ headers: [String: String]?) -> Bool {
            headers?.contains { contains($0.key) || contains($0.value) } ?? false
        }
        return contains(record.url.absoluteString)
            || contains(record.statusCode.map(String.init))
            || contains(record.request.headers)
            || contains(record.response?.headers)
            || contains(record.request.bodyString)
            || contains(record.response?.bodyString)
    }
}

/// Тип ответа для фильтра
public enum ContentTypeFilter: String, Sendable, CaseIterable {
    case json
    case image
    case text
    case other

    public func matches(_ contentType: ContentType) -> Bool {
        self == Self(contentType)
    }

    private init(_ contentType: ContentType) {
        switch contentType {
        case .json: self = .json
        case .image: self = .image
        case .xml, .html, .plainText, .formUrlEncoded: self = .text
        default: self = .other
        }
    }

    public var displayName: String {
        switch self {
        case .json: return "JSON"
        case .image: return "Images"
        case .text: return "Text, HTML, XML"
        case .other: return "Other"
        }
    }
}
