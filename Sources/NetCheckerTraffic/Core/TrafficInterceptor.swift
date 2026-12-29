import Foundation
import Combine

/// Запускает и останавливает перехват
@MainActor
public final class TrafficInterceptor: ObservableObject {
    /// Общий экземпляр
    public static let shared = TrafficInterceptor()

    /// Идёт ли перехват
    @Published public private(set) var isRunning = false

    /// Текущие настройки
    public private(set) var configuration = InterceptorConfiguration.default

    private init() {}

    // MARK: - Запуск

    /// Начать перехват с указанными настройками
    public func start(configuration: InterceptorConfiguration = .default) {
        guard !isRunning else {
            print("[NetChecker] Interception is already running, the new configuration is ignored")
            return
        }
        self.configuration = configuration
        TrafficStore.shared.maxRecords = configuration.maxRecords
        NetCheckerURLProtocol.updateConfiguration(configuration)
        NetCheckerURLProtocol.setIntercepting(true)

        if configuration.level != .manual { URLProtocol.registerClass(NetCheckerURLProtocol.self) }
        if configuration.level == .full { SessionSwizzler.shared.activate() }
        if configuration.mcp.enabled { MCPServer.shared.start(configuration: configuration.mcp) }
        isRunning = true
    }

    /// Начать перехват с указанным уровнем
    public func start(level: InterceptionLevel) {
        start(configuration: InterceptorConfiguration(level: level))
    }

    /// Остановить перехват и MCP-сервер
    public func stop() {
        guard isRunning else { return }
        MCPServer.shared.stop()
        NetCheckerURLProtocol.setIntercepting(false)
        URLProtocol.unregisterClass(NetCheckerURLProtocol.self)
        SessionSwizzler.shared.deactivate()
        isRunning = false
    }

    // MARK: - Сертификаты

    /// Принимать любой сертификат этих хостов: самоподписанный, просроченный, выданный Charles или Proxyman.
    /// Действует и на уже запущенный перехват.
    public func allowSelfSignedCertificates(for hosts: Set<String>) {
        configuration.ssl.trustMode = .allowSelfSigned(hosts: hosts)
        NetCheckerURLProtocol.updateConfiguration(configuration)
    }
}
