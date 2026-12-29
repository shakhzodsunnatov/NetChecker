import Foundation

/// Решает, перехватывать ли запрос. Строится один раз при старте, чтобы не разбирать настройки на каждый запрос.
struct InterceptionFilter: Sendable {
    private let captureHosts: Set<String>?
    private let ignoreHosts: Set<String>
    private let captureMethods: Set<HTTPMethod>?
    private let ignorePaths: [NSRegularExpression]
    private let shouldIntercept: (@Sendable (URLRequest) -> Bool)?

    init(_ configuration: InterceptorConfiguration) {
        captureHosts = configuration.captureHosts.map { Set($0.map { $0.lowercased() }) }
        ignoreHosts = Set(configuration.ignoreHosts.map { $0.lowercased() })
        captureMethods = configuration.captureMethods
        ignorePaths = configuration.ignorePathPatterns.compactMap {
            try? NSRegularExpression(pattern: $0, options: .caseInsensitive)
        }
        shouldIntercept = configuration.shouldIntercept
    }

    func allows(_ request: URLRequest) -> Bool {
        guard let url = request.url,
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased() else { return false }

        if ignoreHosts.contains(host) { return false }
        if let captureHosts, !captureHosts.contains(host) { return false }
        if let captureMethods, !captureMethods.contains(HTTPMethod(from: request)) { return false }

        let path = url.path
        let range = NSRange(path.startIndex..., in: path)
        if ignorePaths.contains(where: { $0.firstMatch(in: path, range: range) != nil }) { return false }

        return shouldIntercept?(request) ?? true
    }
}
