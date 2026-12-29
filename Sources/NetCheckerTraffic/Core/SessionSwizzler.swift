import Foundation
import ObjectiveC

/// Добавляет `NetCheckerURLProtocol` во все `URLSessionConfiguration` приложения
@MainActor
final class SessionSwizzler {
    static let shared = SessionSwizzler()

    private var isActive = false

    func activate() {
        guard !isActive else { return }
        exchangeImplementations()
        isActive = true
    }

    func deactivate() {
        guard isActive else { return }
        // Повторный обмен возвращает исходные реализации
        exchangeImplementations()
        isActive = false
    }

    private func exchangeImplementations() {
        let type = URLSessionConfiguration.self
        exchange(
            class_getClassMethod(type, #selector(getter: URLSessionConfiguration.default)),
            class_getClassMethod(type, #selector(getter: URLSessionConfiguration.nc_swizzled_default))
        )
        exchange(
            class_getClassMethod(type, #selector(getter: URLSessionConfiguration.ephemeral)),
            class_getClassMethod(type, #selector(getter: URLSessionConfiguration.nc_swizzled_ephemeral))
        )
        exchange(
            class_getInstanceMethod(type, #selector(getter: URLSessionConfiguration.protocolClasses)),
            class_getInstanceMethod(type, #selector(getter: URLSessionConfiguration.nc_swizzled_protocolClasses))
        )
    }

    private func exchange(_ original: Method?, _ replacement: Method?) {
        guard let original, let replacement else { return }
        method_exchangeImplementations(original, replacement)
    }
}

// MARK: - URLSessionConfiguration

extension URLSessionConfiguration {
    // После обмена реализациями эти свойства вызывают исходный код Apple, а не сами себя.

    @objc dynamic class var nc_swizzled_default: URLSessionConfiguration {
        let configuration = Self.nc_swizzled_default
        configuration.addNetCheckerProtocol()
        return configuration
    }

    @objc dynamic class var nc_swizzled_ephemeral: URLSessionConfiguration {
        let configuration = Self.nc_swizzled_ephemeral
        configuration.addNetCheckerProtocol()
        return configuration
    }

    @objc dynamic var nc_swizzled_protocolClasses: [AnyClass]? {
        Self.withNetCheckerProtocol(self.nc_swizzled_protocolClasses)
    }

    private static func withNetCheckerProtocol(_ classes: [AnyClass]?) -> [AnyClass] {
        let classes = classes ?? []
        guard !classes.contains(where: { $0 == NetCheckerURLProtocol.self }) else { return classes }
        return [NetCheckerURLProtocol.self] + classes
    }

    /// Перехватывать запросы этой сессии. Нужно только при уровне `.manual`.
    public func addNetCheckerProtocol() {
        protocolClasses = Self.withNetCheckerProtocol(protocolClasses)
    }
}
