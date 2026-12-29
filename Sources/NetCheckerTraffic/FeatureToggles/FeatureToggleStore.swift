import Foundation
import Combine
import os

public extension Notification.Name {
    /// Флаг принудительно включили, выключили или вернули к значению сервера. `object` — `FeatureToggleStore`.
    static let netCheckerFeatureToggleDidChange = Notification.Name("NetCheckerFeatureToggleDidChange")
}

/// Фиче-флаги приложения с возможностью принудительно включить или выключить любой из них.
///
/// NetChecker не заменяет сервис флагов, а только перекрывает его ответ:
/// ```swift
/// func isEnabled(_ key: String) -> Bool {
///     FeatureToggleStore.shared.override(for: key) ?? remoteFlags[key] ?? false
/// }
/// ```
/// Методы чтения работают на любом потоке.
public final class FeatureToggleStore: ObservableObject, @unchecked Sendable {
    public static let shared = FeatureToggleStore()

    private struct State: Sendable {
        var toggles: [FeatureToggle] = []
        var overrides: [String: Bool] = [:]
        var remote: [String: Bool] = [:]
    }

    private static let key = "NetCheckerFeatureToggles"

    private let state: OSAllocatedUnfairLock<State>
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let overrides = defaults.dictionary(forKey: Self.key) as? [String: Bool] ?? [:]
        state = OSAllocatedUnfairLock(initialState: State(overrides: overrides))
    }

    // MARK: - Настройка из кода

    /// Зарегистрировать флаги, чтобы они появились в списке. Уже известные ключи обновляются.
    public func register(_ toggles: [FeatureToggle]) {
        change { state in
            let keys = Set(toggles.map(\.key))
            state.toggles = state.toggles.filter { !keys.contains($0.key) } + toggles
        }
    }

    /// Передать значения сервера, чтобы список показывал настоящее состояние флага.
    /// Ключи, которых нет в списке, добавятся сами.
    public func setRemoteValues(_ values: [String: Bool]) {
        change { state in
            state.remote = values
            let known = Set(state.toggles.map(\.key))
            state.toggles += values.keys.filter { !known.contains($0) }.sorted().map { FeatureToggle(key: $0) }
        }
    }

    // MARK: - Чтение

    /// Зарегистрированные флаги
    public var toggles: [FeatureToggle] {
        state.withLock { $0.toggles }
    }

    /// Принудительное значение. `nil` — флаг не перекрыт, нужно использовать значение приложения.
    public func override(for key: String) -> Bool? {
        state.withLock { $0.overrides[key] }
    }

    /// Итоговое значение: принудительное, затем серверное, затем значение по умолчанию
    public func isEnabled(_ key: String) -> Bool {
        state.withLock { $0.overrides[key] ?? Self.originalValue(key, in: $0) }
    }

    /// Значение без учёта принудительного
    public func originalValue(for key: String) -> Bool {
        state.withLock { Self.originalValue(key, in: $0) }
    }

    /// Сколько зарегистрированных флагов перекрыто
    public var overrideCount: Int {
        state.withLock { state in state.toggles.reduce(0) { state.overrides[$1.key] == nil ? $0 : $0 + 1 } }
    }

    // MARK: - Изменение

    /// Принудительно включить или выключить флаг. `nil` возвращает значение приложения.
    public func setOverride(_ value: Bool?, for key: String) {
        change { $0.overrides[key] = value }
        saveOverrides()
    }

    /// Вернуть все флаги к значениям приложения
    public func resetOverrides() {
        change { $0.overrides = [:] }
        saveOverrides()
    }

    // MARK: - Private

    private static func originalValue(_ key: String, in state: State) -> Bool {
        state.remote[key] ?? state.toggles.first { $0.key == key }?.defaultValue ?? false
    }

    private func change(_ body: @Sendable (inout State) -> Void) {
        state.withLock(body)
        if Thread.isMainThread {
            objectWillChange.send()
        } else {
            DispatchQueue.main.async { self.objectWillChange.send() }
        }
    }

    private func saveOverrides() {
        defaults.set(state.withLock { $0.overrides }, forKey: Self.key)
        NotificationCenter.default.post(name: .netCheckerFeatureToggleDidChange, object: self)
    }
}
