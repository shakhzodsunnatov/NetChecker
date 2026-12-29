import Foundation
import os

/// Перенаправляет запросы на выбранные серверы. Работает на любом потоке: `EnvironmentStore` передаёт сюда
/// только группы, в которых сервер выбран.
final class EnvironmentRewriter: Sendable {
    static let shared = EnvironmentRewriter()

    struct Route: Sendable {
        let environments: [ServerEnvironment]
        let additionalHosts: [String]
        let target: ServerEnvironment

        /// Кодированный путь исходного сервера, если адрес относится к этой группе
        fileprivate func sourcePath(of url: URL) -> String? {
            guard let host = url.host?.lowercased() else { return nil }
            let path = url.trimmedPath
            // Самый длинный путь первым: `/api/v2` подходит точнее, чем `/api`
            let source = environments
                .filter { $0.baseURL.host?.lowercased() == host && $0.baseURL.port == url.port }
                .map { $0.baseURL.trimmedPath }
                .filter { $0.isEmpty || path == $0 || path.hasPrefix($0 + "/") }
                .max { $0.count < $1.count }
            if let source { return source }
            return additionalHosts.contains { Self.matches(host, pattern: $0) } ? "" : nil
        }

        private static func matches(_ host: String, pattern: String) -> Bool {
            let expression = pattern.lowercased().components(separatedBy: "*")
                .map(NSRegularExpression.escapedPattern(for:))
                .joined(separator: ".*")
            return host.range(of: "^\(expression)$", options: .regularExpression) != nil
        }
    }

    private let routes = OSAllocatedUnfairLock(initialState: [Route]())

    func update(_ newRoutes: [Route]) {
        routes.withLock { $0 = newRoutes }
    }

    /// Запрос на выбранный сервер и название этого сервера. Если адрес не относится ни к одной группе,
    /// возвращается исходный запрос.
    func apply(to request: URLRequest) -> (request: URLRequest, environment: String?) {
        guard let url = request.url, let (target, newURL) = resolve(url) else { return (request, nil) }
        var request = request
        request.url = newURL
        for (name, value) in target.headers { request.setValue(value, forHTTPHeaderField: name) }
        return (request, target.name)
    }

    func resolve(_ url: URL) -> (target: ServerEnvironment, url: URL)? {
        for route in routes.withLock({ $0 }) {
            guard let sourcePath = route.sourcePath(of: url),
                  var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { continue }
            let target = route.target.baseURL
            // Для `wss://` меняется только сервер: сокеты остаются сокетами
            let isSocket = components.scheme?.lowercased().hasPrefix("ws") ?? false
            if isSocket {
                components.scheme = target.scheme?.lowercased() == "http" ? "ws" : "wss"
            } else {
                components.scheme = target.scheme
            }
            components.host = target.host
            components.port = target.port
            components.percentEncodedPath = target.trimmedPath + components.percentEncodedPath.dropFirst(sourcePath.count)
            guard let result = components.url else { continue }
            return (route.target, result)
        }
        return nil
    }

    func trustsAnyCertificate(of host: String) -> Bool {
        routes.withLock { $0 }.contains {
            $0.target.allowsSelfSignedCertificate
                && $0.target.baseURL.host?.caseInsensitiveCompare(host) == .orderedSame
        }
    }

    /// Значение переменной первого выбранного сервера, у которого она задана
    func variable(_ key: String) -> String? {
        routes.withLock { $0 }.lazy.compactMap { $0.target.variables[key] }.first
    }
}

private extension URL {
    /// Путь без косой черты в конце; у адреса без пути — пустая строка. Остаётся кодированным, чтобы `%2F`
    /// внутри сегмента не превратился в разделитель.
    var trimmedPath: String {
        let path = URLComponents(url: self, resolvingAgainstBaseURL: true)?.percentEncodedPath ?? path
        return path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
