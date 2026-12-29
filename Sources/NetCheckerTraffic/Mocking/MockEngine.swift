import Foundation
import Combine

/// Хранит правила моков и их состояние
@MainActor
public final class MockEngine: ObservableObject {
    public static let shared = MockEngine()

    /// Все правила в порядке проверки: отдельные и из наборов
    @Published public private(set) var rules: [MockRule] = []

    /// Наборы, описанные в коде
    @Published public private(set) var collections: [MockCollection] = []

    /// Включены ли моки. Пока выключены, правила не проверяются.
    @Published public var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Key.enabled)
            updateMatcher()
        }
    }

    /// Правила наборов, которые удалили в инспекторе
    @Published private var deletedKeys: Set<String> {
        didSet { defaults.set(deletedKeys.sorted(), forKey: Key.deleted) }
    }

    private enum Key {
        static let rules = "NetCheckerMockRules"
        static let enabled = "NetCheckerMockEnabled"
        static let collectionStates = "NetCheckerMockStates"
        static let deleted = "NetCheckerDeletedMocks"
    }

    private let defaults: UserDefaults
    private let matcher: MockMatcher
    private var isSaveScheduled = false

    init(defaults: UserDefaults = .standard, matcher: MockMatcher = .shared) {
        self.defaults = defaults
        self.matcher = matcher
        isEnabled = defaults.bool(forKey: Key.enabled)
        deletedKeys = Set(defaults.stringArray(forKey: Key.deleted) ?? [])
        if let data = defaults.data(forKey: Key.rules),
           let decoded = try? JSONDecoder().decode([Lossy<MockRule>].self, from: data) {
            rules = Self.sorted(decoded.compactMap(\.value))
        }
        updateMatcher()
    }

    // MARK: - Правила

    /// Добавить правило
    public func addRule(_ rule: MockRule) {
        rules = Self.sorted(rules + [rule])
        rulesChanged()
    }

    /// Заменить правило с тем же `id`. У правил из набора меняется только включённость.
    public func updateRule(_ rule: MockRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        guard rules[index].collectionID == nil else {
            setRuleEnabled(id: rule.id, enabled: rule.isEnabled)
            return
        }
        rules[index] = rule
        rules = Self.sorted(rules)
        rulesChanged()
    }

    /// Удалить правило, добавленное отдельно. Правила из наборов остаются, для них есть `deleteRules(ids:)`.
    public func removeRule(id: UUID) {
        rules.removeAll { $0.id == id && $0.collectionID == nil }
        rulesChanged()
    }

    /// Удалить все правила, кроме наборов
    public func clearRules() {
        rules.removeAll { $0.collectionID == nil }
        rulesChanged()
    }

    /// Включить или выключить правило
    public func setRuleEnabled(id: UUID, enabled: Bool) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        let collection = collections.first { $0.id == rules[index].collectionID }
        if enabled, collection?.selection == .single {
            for other in rules.indices where rules[other].collectionID == collection?.id {
                rules[other].isEnabled = false
            }
        }
        rules[index].isEnabled = enabled
        rules[index].activationCount = 0
        rulesChanged()
    }

    /// Удалить любые правила, в том числе из наборов. Правила наборов не появятся и после перезапуска,
    /// пока их не вернёт `restoreCollections()`.
    public func deleteRules(ids: some Sequence<UUID>) {
        let ids = Set(ids)
        deletedKeys.formUnion(rules.filter { ids.contains($0.id) }.compactMap(Self.stateKey))
        rules.removeAll { ids.contains($0.id) }
        rulesChanged()
    }

    // MARK: - Наборы

    /// Есть ли в наборах удалённые правила, которые можно вернуть
    public var hasDeletedCollectionRules: Bool {
        collections.contains { $0.rules.contains { Self.stateKey($0).map(deletedKeys.contains) ?? false } }
    }

    /// Вернуть удалённые правила наборов такими, как они описаны в коде
    public func restoreCollections() {
        save()
        deletedKeys = []
        register(collections)
    }

    /// Зарегистрировать наборы. Вызывайте при каждом запуске: содержимое обновится из кода, а выбранные
    /// правила останутся включёнными.
    public func register(_ newCollections: [MockCollection]) {
        let states = defaults.dictionary(forKey: Key.collectionStates) as? [String: Bool] ?? [:]
        let ids = Set(newCollections.map(\.id))
        let previousIDs = Dictionary(
            rules.compactMap { rule in Self.stateKey(rule).map { ($0, rule.id) } },
            uniquingKeysWith: { first, _ in first }
        )

        var added: [MockRule] = []
        for collection in newCollections {
            var hasEnabled = false
            for var rule in collection.rules {
                guard let key = Self.stateKey(rule), !deletedKeys.contains(key) else { continue }
                rule.id = previousIDs[key] ?? rule.id
                rule.isEnabled = states[key] ?? rule.isEnabled
                if collection.selection == .single {
                    rule.isEnabled = rule.isEnabled && !hasEnabled
                    hasEnabled = hasEnabled || rule.isEnabled
                }
                added.append(rule)
            }
        }
        collections = collections.filter { !ids.contains($0.id) } + newCollections
        rules = Self.sorted(rules.filter { !ids.contains($0.collectionID ?? "") } + added)
        updateMatcher()
    }

    // MARK: - Подсказки для интерфейса

    /// Включённое правило с теми же условиями, которое срабатывает раньше этого
    public func ruleOverriding(_ rule: MockRule) -> MockRule? {
        rules.prefix { $0.id != rule.id }.first { $0.isEnabled && $0.matching == rule.matching && $0.limits == nil }
    }

    func setActivationCount(_ count: Int, for id: UUID) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[index].activationCount = max(rules[index].activationCount, count)
    }

    // MARK: - Private

    private func rulesChanged() {
        updateMatcher()
        // При запуске приложение часто добавляет много правил подряд: сохраняем их один раз
        guard !isSaveScheduled else { return }
        isSaveScheduled = true
        DispatchQueue.main.async { [weak self] in self?.save() }
    }

    func save() {
        isSaveScheduled = false
        defaults.set(try? JSONEncoder().encode(rules.filter { $0.collectionID == nil }), forKey: Key.rules)

        var states = defaults.dictionary(forKey: Key.collectionStates) as? [String: Bool] ?? [:]
        for rule in rules {
            if let key = Self.stateKey(rule) { states[key] = rule.isEnabled }
        }
        deletedKeys.forEach { states[$0] = nil }
        defaults.set(states, forKey: Key.collectionStates)
    }

    private func updateMatcher() {
        matcher.update(rules: isEnabled ? rules : [])
    }

    private static func stateKey(_ rule: MockRule) -> String? {
        rule.collectionID.map { "\($0)/\(rule.name)" }
    }

    private static func sorted(_ rules: [MockRule]) -> [MockRule] {
        rules.enumerated()
            .sorted { ($1.element.priority, $0.offset) < ($0.element.priority, $1.offset) }
            .map(\.element)
    }
}

/// Одно правило, которое не удалось прочитать, не должно терять остальные
private struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

// MARK: - Короткая запись

public extension MockEngine {
    /// Отвечать на запросы заданным ответом
    func mock(url pattern: String, method: HTTPMethod? = nil, response: MockResponse) {
        addRule(MockRule(name: pattern, matching: .url(pattern, method: method), action: .respond(response)))
    }

    /// Отвечать на запросы строкой JSON
    func mockJSON(url pattern: String, method: HTTPMethod? = nil, json: String, statusCode: Int = 200) {
        mock(url: pattern, method: method, response: .json(json, statusCode: statusCode))
    }

    /// Возвращать на запросы сетевую ошибку
    func mockError(url pattern: String, method: HTTPMethod? = nil, error: MockError) {
        addRule(MockRule(name: pattern, matching: .url(pattern, method: method), action: .error(error)))
    }

    /// Замедлить настоящие запросы
    func mockDelay(url pattern: String, method: HTTPMethod? = nil, seconds: TimeInterval) {
        addRule(MockRule(name: pattern, matching: .url(pattern, method: method), action: .delay(seconds: seconds)))
    }
}
