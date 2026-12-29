import Foundation

/// Набор моков, описанный в коде приложения.
///
/// Содержимое набора всегда берётся из кода, а включённые правила запоминаются между запусками.
/// ```swift
/// MockCollection(id: "history", title: "History", selection: .single, rules: [
///     MockRule(name: "Empty", matching: .url("*/v1/history*"), action: .respond(.json("[]"))),
///     MockRule(name: "Offline", matching: .url("*/v1/history*"), action: .error(.noConnection)),
/// ])
/// ```
public struct MockCollection: Sendable, Identifiable {
    /// Сколько правил можно включить одновременно
    public enum Selection: Sendable {
        /// Любое количество
        case any
        /// Одно: включение правила выключает остальные. Подходит для вариантов одного ответа.
        case single
    }

    /// Постоянный идентификатор, по нему запоминаются включённые правила
    public let id: String

    /// Заголовок в списке моков
    public let title: String

    public let selection: Selection

    /// Правила. Названия внутри набора не должны повторяться.
    public let rules: [MockRule]

    /// - Parameters:
    ///   - enabledByDefault: Названия правил, включённых при первом запуске. Остальные выключены,
    ///     `isEnabled` самих правил не учитывается.
    public init(
        id: String,
        title: String,
        selection: Selection = .any,
        enabledByDefault: Set<String> = [],
        rules: [MockRule]
    ) {
        self.id = id
        self.title = title
        self.selection = selection
        self.rules = rules.map {
            var rule = $0
            rule.isEnabled = enabledByDefault.contains(rule.name)
            rule.collectionID = id
            return rule
        }
    }
}
