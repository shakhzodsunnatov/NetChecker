import Foundation

/// Запрос и ответ целиком одним текстом — то, что копируют и отправляют коллегам.
public enum FullAPIFormatter {
    /// Текст одного запроса
    /// - Parameter hidingSecrets: заменить токены, пароли и cookies на `***`
    public static func text(for record: TrafficRecord, hidingSecrets: Bool = false) -> String {
        var sections = ["══════ REQUEST ══════"]
        sections.append("[\(record.method.rawValue)] \(urlString(record.url, hidingSecrets: hidingSecrets))")
        sections.append("Time: \(timeFormatter.string(from: record.timestamp)) | \(record.formattedDuration)")
        sections += headerSection(record.request.headers, hidingSecrets: hidingSecrets)
        sections += bodySection(record.request.body, size: record.request.bodySize, hidingSecrets: hidingSecrets)

        sections.append("══════ RESPONSE ══════")
        sections.append(statusLine(for: record))
        if let response = record.response {
            sections += headerSection(response.headers, hidingSecrets: hidingSecrets)
            sections += bodySection(response.body, size: response.bodySize, hidingSecrets: hidingSecrets)
        }
        return sections.joined(separator: "\n\n") + "\n"
    }

    /// Текст нескольких запросов в порядке их отправки
    public static func text(for records: [TrafficRecord], hidingSecrets: Bool = false) -> String {
        guard records.count > 1 else {
            return records.first.map { text(for: $0, hidingSecrets: hidingSecrets) } ?? ""
        }
        let ordered = records.sorted { $0.timestamp < $1.timestamp }
        return ordered.enumerated()
            .map { "▌ \($0.offset + 1) / \(ordered.count)\n\n" + text(for: $0.element, hidingSecrets: hidingSecrets) }
            .joined(separator: "\n\n")
    }

    /// Короткий заголовок: `POST /v1/login · 200` или `3 requests`
    public static func title(for records: [TrafficRecord]) -> String {
        guard records.count == 1, let record = records.first else { return "\(records.count) requests" }
        return "\(record.method.rawValue) \(record.path) · \(shortStatus(of: record))"
    }

    /// Имя `.txt` файла для этих запросов
    public static func fileName(for records: [TrafficRecord]) -> String {
        let name: String
        if records.count == 1, let record = records.first {
            let path = record.path.split(separator: "/").suffix(3).joined(separator: "-")
            name = "\(record.method.rawValue)_\(path)_\(shortStatus(of: record))"
        } else {
            name = "\(records.count)-requests"
        }
        let safe = name.unicodeScalars.map { allowedInFileName.contains($0) ? Character($0) : "-" }
        let date = fileDateFormatter.string(from: records.map(\.timestamp).min() ?? Date())
        return "\(String(safe).prefix(80))_\(date).txt"
    }

    // MARK: - Private

    private static func headerSection(_ headers: [String: String], hidingSecrets: Bool) -> [String] {
        guard !headers.isEmpty else { return [] }
        let shown = hidingSecrets ? HeaderFormatter.redact(headers) : headers
        let lines = shown.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        return ["── Headers ──\n" + lines.joined(separator: "\n")]
    }

    private static func bodySection(_ body: Data?, size: Int64, hidingSecrets: Bool) -> [String] {
        guard let body, !body.isEmpty else {
            return size > 0 ? ["── Body ──\n(not captured, \(BodySizeFormatter.format(bytes: size)))"] : []
        }
        guard let text = String(data: body, encoding: .utf8) else {
            return ["── Body ──\n(binary, \(BodySizeFormatter.format(bytes: size)))"]
        }
        let hidden = hidingSecrets ? JSONFormatter.sensitiveFields : []
        if let json = JSONFormatter.format(body, hiding: hidden) {
            return ["── Body ──\n" + json]
        }
        return ["── Body ──\n" + (hidingSecrets ? redactForm(text) : text)]
    }

    private static func statusLine(for record: TrafficRecord) -> String {
        if let response = record.response {
            var line = "Status: \(response.statusCode)"
            if response.bodySize > 0 { line += " | \(BodySizeFormatter.format(bytes: response.bodySize))" }
            if record.isMocked { line += " | mock" }
            return line
        }
        switch record.state {
        case .pending: return "Status: Pending..."
        case .failed(let error): return "Status: Failed\nError: \(error.localizedDescription) (\(error.domain) \(error.code))"
        case .cancelled: return "Status: Cancelled"
        case .completed: return "Status: No response"
        }
    }

    private static func shortStatus(of record: TrafficRecord) -> String {
        record.statusCode.map(String.init) ?? record.state.displayName.lowercased()
    }

    private static func urlString(_ url: URL, hidingSecrets: Bool) -> String {
        guard hidingSecrets, var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let query = components.percentEncodedQuery else { return url.absoluteString }
        components.percentEncodedQuery = redactForm(query)
        return components.string ?? url.absoluteString
    }

    /// `login=a&password=b` → `login=a&password=***`
    private static func redactForm(_ text: String) -> String {
        text.split(separator: "&", omittingEmptySubsequences: false).map { pair in
            guard let separator = pair.firstIndex(of: "="),
                  sensitiveParameters.contains(pair[..<separator].lowercased()) else { return String(pair) }
            return pair[...separator] + "***"
        }.joined(separator: "&")
    }

    private static let sensitiveParameters = JSONFormatter.sensitiveFields.union(["key", "signature", "sign"])

    private static let allowedInFileName = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))

    private static let timeFormatter = makeFormatter("yyyy-MM-dd HH:mm:ss")
    private static let fileDateFormatter = makeFormatter("yyyy-MM-dd_HH-mm-ss")

    private static func makeFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
}
