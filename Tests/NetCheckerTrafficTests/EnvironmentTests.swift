import XCTest
@testable import NetCheckerTrafficCore

@MainActor
final class EnvironmentTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "NetCheckerEnvironmentTests"

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    private let rewriter = EnvironmentRewriter()

    private func makeStore() -> EnvironmentStore {
        let store = EnvironmentStore(defaults: defaults, rewriter: rewriter)
        store.register([EnvironmentGroup(
            name: "API",
            environments: [
                .production(URL(string: "https://api.test.com")!),
                ServerEnvironment(
                    name: "Development", kind: .development, baseURL: URL(string: "http://localhost:8080/v2/")!,
                    headers: ["X-Env": "dev"], variables: ["socket": "ws://localhost"], allowsSelfSignedCertificate: true
                )
            ],
            additionalHosts: ["*.cdn.test.com"]
        )])
        return store
    }

    private func resolve(_ url: String) -> String {
        rewriter.resolve(URL(string: url)!)?.url.absoluteString ?? url
    }

    func testRequestsAreUntouchedUntilServerIsSelected() {
        let store = makeStore()
        XCTAssertNil(store.selectedEnvironment(in: "API"))
        XCTAssertEqual(resolve("https://api.test.com/users?a=1"), "https://api.test.com/users?a=1")
        XCTAssertNil(rewriter.variable("socket"))
    }

    func testRewriting() {
        let store = makeStore()
        store.select("Development", in: "API")
        XCTAssertEqual(resolve("https://api.test.com/users/a%2Fb?q=1%2B1#x"),
                       "http://localhost:8080/v2/users/a%2Fb?q=1%2B1#x")
        XCTAssertEqual(resolve("https://api.test.com"), "http://localhost:8080/v2")
        XCTAssertEqual(resolve("https://img.cdn.test.com/a.png"), "http://localhost:8080/v2/a.png")
        XCTAssertEqual(resolve("wss://api.test.com/live"), "ws://localhost:8080/v2/live")
        XCTAssertEqual(resolve("https://other.com/users"), "https://other.com/users")
        XCTAssertEqual(rewriter.variable("socket"), "ws://localhost")

        // Адрес уже на нужном сервере: базовый путь не должен добавиться второй раз
        XCTAssertEqual(resolve("http://localhost:8080/v2/users"), "http://localhost:8080/v2/users")
        // И обратно: базовый путь исходного сервера убирается
        store.select("Production", in: "API")
        XCTAssertEqual(resolve("http://localhost:8080/v2/users"), "https://api.test.com/users")
    }

    func testReadingOffMainThread() async {
        let staging = ServerEnvironment(name: "Staging", baseURL: URL(string: "https://staging.test.com")!,
                                        variables: ["socket": "wss://staging.test.com"])
        EnvironmentRewriter.shared.update([.init(environments: [], additionalHosts: ["api.test.com"], target: staging)])
        defer { EnvironmentRewriter.shared.update([]) }

        let (url, socket) = await Task.detached {
            (EnvironmentStore.resolve(URL(string: "https://api.test.com/a")!), EnvironmentStore.variable("socket"))
        }.value
        XCTAssertEqual(url.absoluteString, "https://staging.test.com/a")
        XCTAssertEqual(socket, "wss://staging.test.com")
    }

    func testHeadersAndCertificates() {
        let rewriter = EnvironmentRewriter()
        let dev = ServerEnvironment(name: "Dev", baseURL: URL(string: "https://dev.test.com")!,
                                    headers: ["X-Env": "dev"], allowsSelfSignedCertificate: true)
        let prod = ServerEnvironment.production(URL(string: "https://api.test.com")!)
        rewriter.update([.init(environments: [prod, dev], additionalHosts: [], target: dev)])

        let (request, name) = rewriter.apply(to: URLRequest(url: URL(string: "https://api.test.com/a")!))
        XCTAssertEqual(name, "Dev")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Env"), "dev")
        XCTAssertTrue(rewriter.trustsAnyCertificate(of: "DEV.test.com"))
        XCTAssertFalse(rewriter.trustsAnyCertificate(of: "api.test.com"))
    }

    func testSelectionAndCustomServersSurviveRelaunch() {
        let store = makeStore()
        store.saveCustom(ServerEnvironment(name: "My Mac", kind: .local, baseURL: URL(string: "http://192.168.1.2")!),
                         in: "API")
        store.select("My Mac", in: "API")

        let relaunched = makeStore()
        XCTAssertEqual(relaunched.groups[0].environments.map(\.name), ["Production", "Development", "My Mac"])
        XCTAssertEqual(relaunched.selectedEnvironment(in: "API")?.name, "My Mac")
        XCTAssertEqual(resolve("https://api.test.com/a"), "http://192.168.1.2/a")

        relaunched.removeCustom("My Mac", in: "API")
        XCTAssertNil(relaunched.selectedEnvironment(in: "API"))
        XCTAssertEqual(resolve("https://api.test.com/a"), "https://api.test.com/a")
    }

    // MARK: - Фиче-флаги

    func testFeatureToggleOverrides() {
        let store = FeatureToggleStore(defaults: defaults)
        store.register([FeatureToggle(key: "new_map", title: "New map", defaultValue: true)])
        XCTAssertNil(store.override(for: "new_map"))
        XCTAssertTrue(store.isEnabled("new_map"))

        store.setRemoteValues(["new_map": false, "chat": true])
        XCTAssertFalse(store.isEnabled("new_map"))
        XCTAssertEqual(store.toggles.map(\.key), ["new_map", "chat"])

        store.setOverride(true, for: "new_map")
        XCTAssertEqual(store.override(for: "new_map"), true)
        XCTAssertFalse(store.originalValue(for: "new_map"))
        XCTAssertEqual(FeatureToggleStore(defaults: defaults).override(for: "new_map"), true, "Сохраняется между запусками")

        store.resetOverrides()
        XCTAssertNil(store.override(for: "new_map"))
        XCTAssertEqual(store.overrideCount, 0)
    }
}
