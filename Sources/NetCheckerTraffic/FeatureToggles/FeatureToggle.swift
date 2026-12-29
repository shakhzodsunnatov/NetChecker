import Foundation

/// Описание фиче-флага, которым можно управлять из NetChecker
public struct FeatureToggle: Sendable, Identifiable, Hashable {
    public var id: String { key }

    /// Ключ флага — тот же, что у сервера или в коде
    public let key: String

    /// Название в списке
    public let title: String

    /// Пояснение под названием
    public let details: String?

    /// Раздел списка
    public let group: String

    /// Значение, если сервер ещё ничего не прислал
    public let defaultValue: Bool

    public init(
        key: String,
        title: String? = nil,
        details: String? = nil,
        group: String = "Features",
        defaultValue: Bool = false
    ) {
        self.key = key
        self.title = title ?? key
        self.details = details
        self.group = group
        self.defaultValue = defaultValue
    }
}
