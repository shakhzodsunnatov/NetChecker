import XCTest
import os
@testable import NetCheckerTrafficCore

@MainActor
final class MockTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "NetCheckerMockTests"

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: - Шаблоны адресов

    func testURLPatterns() {
        func matches(_ pattern: String, _ url: String) -> Bool { MockURLPattern(pattern).matches(url) }

        XCTAssertTrue(matches("/api/users", "https://a.com/API/users/7"))
        XCTAssertFalse(matches("/api/users", "https://a.com/api/cars"))
        XCTAssertTrue(matches("*/users/*/avatar", "https://a.com/users/7/avatar"))
        XCTAssertFalse(matches("*a.com/x*", "https://aXcom/x"))
        XCTAssertTrue(matches("*/api/(?!auth|version)*", "https://a.com/api/cars"))
        XCTAssertFalse(matches("*/api/(?!auth|version)*", "https://a.com/api/auth/refresh"))
        XCTAssertTrue(matches("*/search?q=*", "https://a.com/search?q=1"))
        // Шаблон, который не читается как регулярное выражение, не должен подходить ко всем запросам
        XCTAssertFalse(matches("*/items[*", "https://a.com/other"))
        XCTAssertTrue(matches("*/items[*", "https://a.com/items[0"))
    }

    func testMatchingConditions() {
        var request = URLRequest(url: URL(string: "https://a.com/x")!)
        request.httpMethod = "POST"
        request.setValue("1", forHTTPHeaderField: "X-Scene")
        request.httpBody = Data("hello".utf8)

        XCTAssertTrue(MockMatching(method: .post, host: "A.com", headers: ["x-scene": "1"], bodyContains: "ell")
            .matches(request: request))
        XCTAssertFalse(MockMatching(headers: ["X-Scene": "2"]).matches(request: request))
        XCTAssertFalse(MockMatching(method: .get).matches(request: request))
        XCTAssertFalse(MockMatching(bodyContains: "bye").matches(request: request))
    }

    // MARK: - Выбор правила

    func testExactPathIgnoresHostAndQuery() {
        func matches(_ url: String) -> Bool {
            MockMatching(path: "/v1/users").matches(request: URLRequest(url: URL(string: url)!))
        }
        XCTAssertTrue(matches("https://a.com/v1/users?page=2"))
        XCTAssertTrue(matches("https://dev.b.com/v1/users"))
        XCTAssertFalse(matches("https://a.com/v1/users/7"))
    }

    func testPriorityLimitsAndDisabling() async {
        let matcher = MockMatcher()
        let engine = MockEngine(defaults: defaults, matcher: matcher)
        let request = URLRequest(url: URL(string: "https://a.com/x")!)
        engine.addRule(MockRule(name: "low", matching: .url("/x"), action: .passthrough))
        engine.addRule(MockRule(name: "high", priority: 5, matching: .url("/x"), action: .passthrough, limits: .once()))

        XCTAssertNil(matcher.match(request), "Моки выключены")
        engine.isEnabled = true
        XCTAssertEqual(matcher.match(request)?.ruleName, "high")
        XCTAssertEqual(matcher.match(request)?.ruleName, "low")

        // Повторное включение даёт правилу новый счётчик
        let id = engine.rules[0].id
        engine.setRuleEnabled(id: id, enabled: false)
        engine.setRuleEnabled(id: id, enabled: true)
        XCTAssertEqual(matcher.match(request)?.ruleName, "high")
    }

    func testLimitHoldsUnderConcurrentRequests() {
        let matcher = MockMatcher()
        matcher.update(rules: [MockRule(matching: .url("/x"), action: .passthrough, limits: .times(3))])
        let hits = OSAllocatedUnfairLock(initialState: 0)
        DispatchQueue.concurrentPerform(iterations: 200) { _ in
            if matcher.match(URLRequest(url: URL(string: "https://a.com/x")!)) != nil {
                hits.withLock { $0 += 1 }
            }
        }
        XCTAssertEqual(hits.withLock { $0 }, 3)
    }

    // MARK: - Сохранение

    func testRulesSurviveRelaunchWithoutCounters() {
        let engine = MockEngine(defaults: defaults, matcher: MockMatcher())
        engine.isEnabled = true
        engine.addRule(MockRule(name: "a", matching: .url("/x"), action: .error(.timeout)))
        engine.setActivationCount(4, for: engine.rules[0].id)
        engine.save()

        let relaunched = MockEngine(defaults: defaults, matcher: MockMatcher())
        XCTAssertTrue(relaunched.isEnabled)
        XCTAssertEqual(relaunched.rules.map(\.name), ["a"])
        XCTAssertEqual(relaunched.rules.first?.activationCount, 0)
    }

    func testUnknownRuleDoesNotLoseTheOthers() throws {
        let rule = MockRule(name: "good", matching: .url("/x"), action: .passthrough)
        let good = try JSONSerialization.jsonObject(with: JSONEncoder().encode(rule)) as! [String: Any]
        var old = good
        old["action"] = ["modifyResponse": ["statusCode": 500]]
        defaults.set(try JSONSerialization.data(withJSONObject: [old, good]), forKey: "NetCheckerMockRules")

        XCTAssertEqual(MockEngine(defaults: defaults, matcher: MockMatcher()).rules.map(\.name), ["good"])
    }

    // MARK: - Наборы

    private func collection(_ selection: MockCollection.Selection = .single) -> MockCollection {
        MockCollection(id: "history", title: "History", selection: selection, enabledByDefault: ["empty"], rules: [
            MockRule(name: "empty", matching: .url("/history"), action: .respond(.json("[]"))),
            MockRule(name: "offline", matching: .url("/history"), action: .error(.noConnection))
        ])
    }

    private func enabled(_ engine: MockEngine) -> [String] {
        engine.rules.filter(\.isEnabled).map(\.name)
    }

    func testCollectionRemembersSelectionButTakesContentFromCode() {
        let engine = MockEngine(defaults: defaults, matcher: MockMatcher())
        engine.register([collection()])
        XCTAssertEqual(enabled(engine), ["empty"])

        engine.setRuleEnabled(id: engine.rules[1].id, enabled: true)
        XCTAssertEqual(enabled(engine), ["offline"], "В наборе .single включено одно правило")
        engine.save()

        let relaunched = MockEngine(defaults: defaults, matcher: MockMatcher())
        XCTAssertEqual(relaunched.rules.count, 0, "Правила набора берутся только из кода")
        relaunched.register([collection()])
        XCTAssertEqual(enabled(relaunched), ["offline"])
    }

    func testRegisteringTwiceDoesNotDuplicateRules() {
        let engine = MockEngine(defaults: defaults, matcher: MockMatcher())
        engine.register([collection(.any)])
        let ids = engine.rules.map(\.id)
        engine.register([collection(.any)])
        XCTAssertEqual(engine.rules.map(\.id), ids)
        XCTAssertEqual(engine.collections.count, 1)
    }

    func testCollectionRulesCanNotBeRemovedOrRewritten() {
        let engine = MockEngine(defaults: defaults, matcher: MockMatcher())
        engine.register([collection(.any)])
        var changed = engine.rules[0]
        changed.name = "other"
        engine.updateRule(changed)
        engine.removeRule(id: changed.id)
        engine.clearRules()
        XCTAssertEqual(engine.rules.map(\.name), ["empty", "offline"])
    }

    func testDeletedRulesStayDeletedAfterRelaunchUntilRestored() {
        let engine = MockEngine(defaults: defaults, matcher: MockMatcher())
        engine.register([collection()])
        engine.addRule(MockRule(name: "own", matching: .url("/x"), action: .passthrough))
        engine.setRuleEnabled(id: engine.rules.first { $0.name == "offline" }!.id, enabled: true)
        XCTAssertFalse(engine.hasDeletedCollectionRules)

        engine.deleteRules(ids: engine.rules.map(\.id))
        XCTAssertEqual(engine.rules.count, 0)
        engine.save()

        let relaunched = MockEngine(defaults: defaults, matcher: MockMatcher())
        relaunched.register([collection()])
        XCTAssertEqual(relaunched.rules.count, 0, "Удалённое не возвращается после перезапуска")
        XCTAssertTrue(relaunched.hasDeletedCollectionRules)

        relaunched.restoreCollections()
        XCTAssertEqual(relaunched.rules.map(\.name), ["empty", "offline"], "Свои моки не возвращаются")
        XCTAssertEqual(enabled(relaunched), ["empty"], "Набор возвращается таким, как описан в коде")
        XCTAssertFalse(relaunched.hasDeletedCollectionRules)
    }

    func testDeletingOneRuleKeepsTheRestOfItsCollection() {
        let engine = MockEngine(defaults: defaults, matcher: MockMatcher())
        engine.register([collection(.any)])
        engine.deleteRules(ids: [engine.rules[0].id])
        engine.register([collection(.any)])
        XCTAssertEqual(engine.rules.map(\.name), ["offline"])
    }

    func testOverriddenRuleIsReported() {
        let engine = MockEngine(defaults: defaults, matcher: MockMatcher())
        engine.addRule(MockRule(name: "first", matching: .url("/x"), action: .passthrough))
        engine.addRule(MockRule(name: "second", matching: .url("/x"), action: .passthrough))
        XCTAssertNil(engine.ruleOverriding(engine.rules[0]))
        XCTAssertEqual(engine.ruleOverriding(engine.rules[1])?.name, "first")
    }
}
