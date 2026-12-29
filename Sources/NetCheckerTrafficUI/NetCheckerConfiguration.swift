import NetCheckerTrafficCore

/// Настройки NetChecker, которые приложение задаёт один раз при запуске
public struct NetCheckerConfiguration: Sendable {
    /// Что и как перехватывать
    public var interceptor: InterceptorConfiguration

    /// Как открывать инспектор. Пользователь может изменить это в настройках инспектора.
    public var launchers: Launchers

    /// Серверы, между которыми можно переключаться
    public var environments: [EnvironmentGroup]

    /// Фиче-флаги, которыми можно управлять из инспектора
    public var featureToggles: [FeatureToggle]

    /// Наборы моков
    public var mocks: [MockCollection]

    public init(
        interceptor: InterceptorConfiguration = .default,
        launchers: Launchers = .automatic,
        environments: [EnvironmentGroup] = [],
        featureToggles: [FeatureToggle] = [],
        mocks: [MockCollection] = []
    ) {
        self.interceptor = interceptor
        self.launchers = launchers
        self.environments = environments
        self.featureToggles = featureToggles
        self.mocks = mocks
    }

    /// Способы открыть инспектор. Пустой набор — только `NetChecker.show()`.
    public struct Launchers: OptionSet, Sendable, Hashable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// Встряхнуть устройство
        public static let shake = Launchers(rawValue: 1 << 0)

        /// Кнопка поверх приложения. Её можно перетащить к любому краю.
        public static let button = Launchers(rawValue: 1 << 1)

        /// На устройстве — встряхивание, в симуляторе — ещё и кнопка
        public static var automatic: Launchers {
            #if targetEnvironment(simulator)
            return [.shake, .button]
            #else
            return .shake
            #endif
        }
    }
}
