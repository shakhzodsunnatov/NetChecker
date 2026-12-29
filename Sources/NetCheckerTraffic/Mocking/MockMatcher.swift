import Foundation
import os

/// Подбирает правило для запроса на любом потоке.
///
/// `MockEngine` живёт на главном потоке, поэтому передаёт сюда копию правил при каждом изменении.
final class MockMatcher: Sendable {
    static let shared = MockMatcher()

    struct Match {
        let ruleName: String
        let action: MockAction
    }

    private struct CompiledRule: Sendable {
        let rule: MockRule
        let pattern: MockURLPattern?
    }

    private struct State: Sendable {
        var rules: [CompiledRule] = []
        var activations: [UUID: Int] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Обновить правила. Правила должны быть уже отсортированы по приоритету.
    func update(rules: [MockRule]) {
        let compiled = rules.filter(\.isEnabled).map {
            CompiledRule(rule: $0, pattern: $0.matching.urlPattern.map(MockURLPattern.init))
        }
        // Выключенное правило исчезает из списка вместе со счётчиком, поэтому после включения считает заново
        let ids = Set(compiled.map(\.rule.id))
        state.withLock {
            $0.rules = compiled
            $0.activations = $0.activations.filter { ids.contains($0.key) }
        }
    }

    /// Первое подходящее правило. Срабатывание сразу учитывается в лимите.
    func match(_ request: URLRequest) -> Match? {
        let (rules, activations) = state.withLock { ($0.rules, $0.activations) }

        for compiled in rules {
            let rule = compiled.rule
            let limits = rule.limits
            guard limits?.allows(activations: activations[rule.id] ?? 0) ?? true,
                  rule.matching.matches(request, pattern: compiled.pattern) else { continue }

            // Пока шла проверка, другой запрос мог забрать последнее срабатывание
            let count: Int? = state.withLock {
                let count = $0.activations[rule.id] ?? 0
                guard limits?.allows(activations: count) ?? true else { return nil }
                $0.activations[rule.id] = count + 1
                return count + 1
            }
            guard let count else { continue }

            let id = rule.id
            DispatchQueue.main.async {
                MainActor.assumeIsolated { MockEngine.shared.setActivationCount(count, for: id) }
            }
            return Match(ruleName: rule.name.isEmpty ? "Mock" : rule.name, action: rule.action)
        }
        return nil
    }
}
