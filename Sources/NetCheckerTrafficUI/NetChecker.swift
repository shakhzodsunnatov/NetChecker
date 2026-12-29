@_exported import NetCheckerTrafficCore

/// Точка входа NetChecker.
///
/// ```swift
/// @main
/// struct MyApp: App {
///     init() {
///         #if DEBUG
///         NetChecker.start()
///         #endif
///     }
/// }
/// ```
@MainActor
public enum NetChecker {
    /// Версия библиотеки
    public static let version = "2.0.0"

    /// Запускали ли NetChecker в этом процессе
    public private(set) static var isStarted = false

    /// Начать перехват, зарегистрировать серверы, флаги и моки, включить способы открыть инспектор.
    ///
    /// Вызывайте в самом начале запуска: запросы, отправленные раньше, в список не попадут.
    /// Повторный вызов ничего не меняет.
    public static func start(_ configuration: NetCheckerConfiguration = NetCheckerConfiguration()) {
        guard !isStarted else { return }
        isStarted = true

        // Серверы и моки должны быть готовы раньше первого перехваченного запроса
        EnvironmentStore.shared.register(configuration.environments)
        FeatureToggleStore.shared.register(configuration.featureToggles)
        MockEngine.shared.register(configuration.mocks)

        if !TrafficInterceptor.shared.isRunning {
            TrafficInterceptor.shared.start(configuration: configuration.interceptor)
        }
        InspectorSettings.shared.apply(configuration)
        InspectorLauncher.shared.install()
    }

    /// Открыть инспектор поверх текущего экрана
    public static func show() {
        InspectorLauncher.shared.show()
    }

    /// Закрыть инспектор
    public static func hide() {
        InspectorLauncher.shared.hide()
    }
}
