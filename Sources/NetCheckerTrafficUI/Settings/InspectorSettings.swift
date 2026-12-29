import Combine
import Foundation
import NetCheckerTrafficCore

/// Настройки, которые пользователь меняет в самом инспекторе. Хранятся между запусками.
@MainActor
final class InspectorSettings: ObservableObject {
    static let shared = InspectorSettings()

    /// Как открывать инспектор
    @Published private(set) var launchers = NetCheckerConfiguration.Launchers.automatic

    /// Заменять токены, пароли и cookies на `***`, когда запрос копируют или отправляют
    @Published var hidesSecrets: Bool {
        didSet { defaults.set(hidesSecrets, forKey: Key.hidesSecrets) }
    }

    /// Настройки MCP-сервера из кода приложения
    private(set) var mcp = MCPConfiguration()

    private enum Key {
        static let launchers = "NetCheckerLaunchers"
        static let hidesSecrets = "NetCheckerHidesSecrets"
        static let mcpEnabled = "NetCheckerMCPEnabled"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hidesSecrets = defaults.bool(forKey: Key.hidesSecrets)
    }

    /// Взять значения из кода там, где пользователь ничего не выбирал
    func apply(_ configuration: NetCheckerConfiguration) {
        if let saved = defaults.object(forKey: Key.launchers) as? Int {
            launchers = .init(rawValue: saved)
        } else {
            launchers = configuration.launchers
        }

        mcp = configuration.interceptor.mcp
        if let isEnabled = defaults.object(forKey: Key.mcpEnabled) as? Bool, isEnabled != mcp.enabled {
            setMCPEnabled(isEnabled)
        }
    }

    func set(_ launcher: NetCheckerConfiguration.Launchers, enabled: Bool) {
        if enabled {
            launchers.insert(launcher)
        } else {
            launchers.remove(launcher)
        }
        defaults.set(launchers.rawValue, forKey: Key.launchers)
    }

    func setMCPEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Key.mcpEnabled)
        if enabled {
            MCPServer.shared.start(configuration: mcp)
        } else {
            MCPServer.shared.stop()
        }
    }
}
