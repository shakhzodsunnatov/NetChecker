import XCTest
import Network
@testable import NetCheckerTrafficCore

/// Проверяет перехват на настоящих запросах к серверу внутри теста
@MainActor
final class InterceptionTests: XCTestCase {
    private var server: EchoServer!
    private var store: TrafficStore { .shared }

    override func setUp() async throws {
        server = try await EchoServer.start()
        store.clear()
        MockEngine.shared.isEnabled = true
        TrafficInterceptor.shared.start(configuration: InterceptorConfiguration(maxBodySizeToCapture: 200_000))
    }

    override func tearDown() async throws {
        TrafficInterceptor.shared.stop()
        MockEngine.shared.clearRules()
        MockEngine.shared.isEnabled = false
        EnvironmentStore.shared.select(nil, in: "Test")
        FeatureToggleStore.shared.resetOverrides()
        server.stop()
        store.clear()
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: server.url.appendingPathComponent(path))
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 5
        return request
    }

    /// Запись попадает в хранилище через очередь главного потока, поэтому ждём её
    private func record(_ path: String, file: StaticString = #filePath, line: UInt = #line) async throws -> TrafficRecord {
        for _ in 0..<100 {
            if let record = store.records.last(where: { $0.path == path && $0.state != .pending }) { return record }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        return try XCTUnwrap(nil, "Нет записи \(path)", file: file, line: line)
    }

    // MARK: - Настоящие запросы

    func testRequestIsRecordedWithBodyAndTimings() async throws {
        let (data, _) = try await URLSession.shared.data(for: request("post", method: "POST", body: Data("hello".utf8)))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "POST /post 5")

        let record = try await record("/post")
        XCTAssertEqual(record.request.bodyString, "hello")
        XCTAssertEqual(record.response?.bodyString, "POST /post 5")
        XCTAssertEqual(record.statusCode, 200)
        XCTAssertNotNil(record.timings)
        XCTAssertEqual(record.timings?.protocolName, "http/1.1")
    }

    func testCustomSessionsAreIntercepted() async throws {
        let session = URLSession(configuration: .ephemeral)
        _ = try await session.data(for: request("custom"))
        _ = try await record("/custom")
    }

    func testSenderReturnsTheIdentifierOfItsRecord() async throws {
        let id = RequestSender.send(request("sent", method: "POST", body: Data("abc".utf8)))
        let record = try await record("/sent")
        XCTAssertEqual(record.id, id)
        XCTAssertEqual(record.response?.bodyString, "POST /sent 3")
    }

    func testStreamedBodyReachesTheServer() async throws {
        let payload = Data(repeating: 65, count: 150_000)
        var streamed = request("stream", method: "POST")
        streamed.httpBodyStream = InputStream(data: payload)
        let (data, _) = try await URLSession.shared.data(for: streamed)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "POST /stream 150000")
        let record = try await record("/stream")
        XCTAssertEqual(record.requestSize, 150_000)
    }

    func testLargeBodyIsDeliveredButNotKept() async throws {
        let payload = Data(repeating: 65, count: 300_000)
        let (data, _) = try await URLSession.shared.upload(for: request("large", method: "POST"), from: payload)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "POST /large 300000")
        let record = try await record("/large")
        XCTAssertNil(record.request.body)
        XCTAssertEqual(record.requestSize, 300_000)
    }

    func testRedirectIsRecordedOnce() async throws {
        let (data, response) = try await URLSession.shared.data(for: request("redirect"))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "GET /target 0")
        XCTAssertEqual(response.url?.path, "/target")
        let record = try await record("/redirect")
        XCTAssertEqual(record.redirects.map(\.statusCode), [302])
        XCTAssertEqual(store.count, 1)
    }

    func testCancelledRequestIsRecordedAsCancelled() async throws {
        let task = Task { try await URLSession.shared.data(for: request("hang")) }
        try await Task.sleep(nanoseconds: 200_000_000)
        task.cancel()
        _ = await task.result
        let record = try await record("/hang")
        XCTAssertEqual(record.state, .cancelled)
    }

    func testTimeoutIsRecordedAsError() async throws {
        var hanging = request("hang")
        hanging.timeoutInterval = 1
        do {
            _ = try await URLSession.shared.data(for: hanging)
            XCTFail("Запрос должен завершиться по таймауту")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
        }
        let record = try await record("/hang")
        XCTAssertEqual(record.error?.category, .timeout)
    }

    // MARK: - Моки

    func testMockErrorNeverReachesTheServer() async throws {
        MockEngine.shared.mockError(url: "*/offline", error: .noConnection)
        do {
            _ = try await URLSession.shared.data(for: request("offline"))
            XCTFail("Мок должен вернуть ошибку")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
        }
        XCTAssertEqual(server.requestCount, 0)
        let record = try await record("/offline")
        XCTAssertTrue(record.isMocked)
        XCTAssertTrue(record.isError)
    }

    func testMockResponseWithDelayDoesNotBlockTheMainThread() async throws {
        var response = MockResponse.json(#"{"ok":true}"#, statusCode: 201)
        response.delay = 0.6
        MockEngine.shared.mock(url: "*/slow", response: response)

        let heartbeat = Task { @MainActor in
            var longest = 0.0, last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000)
                longest = max(longest, Date().timeIntervalSince(last))
                last = Date()
            }
            return longest
        }
        let started = Date()
        let (data, reply) = try await URLSession.shared.data(for: request("slow"))
        heartbeat.cancel()

        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(started), 0.6)
        XCTAssertEqual((reply as? HTTPURLResponse)?.statusCode, 201)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"ok":true}"#)
        let longest = await heartbeat.value
        XCTAssertLessThan(longest, 0.3)
        XCTAssertEqual(server.requestCount, 0)
    }

    func testDelayedRequestStillReachesTheServer() async throws {
        MockEngine.shared.mockDelay(url: "*/later", seconds: 0.3)
        let started = Date()
        let (data, _) = try await URLSession.shared.data(for: request("later"))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "GET /later 0")
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(started), 0.3)
    }

    func testMockCanMatchStreamedBody() async throws {
        MockEngine.shared.addRule(MockRule(
            name: "body", matching: MockMatching(bodyContains: "scene-7"), action: .respond(.json("7"))
        ))
        let (data, _) = try await URLSession.shared.data(for: request("any", method: "POST", body: Data("scene-7".utf8)))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "7")
    }

    // MARK: - Окружения

    func testRequestGoesToTheSelectedServer() async throws {
        EnvironmentStore.shared.register([EnvironmentGroup(name: "Test", environments: [
            .production(URL(string: "https://api.netchecker.invalid")!),
            ServerEnvironment(name: "Local", kind: .local, baseURL: server.url.appendingPathComponent("v2"))
        ])])
        EnvironmentStore.shared.select("Local", in: "Test")

        let url = URL(string: "https://api.netchecker.invalid/users")!
        let (data, _) = try await URLSession.shared.data(from: url)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "GET /v2/users 0")
        let record = try await record("/v2/users")
        XCTAssertEqual(record.metadata.environmentName, "Local")
    }
}

/// Маленький HTTP-сервер: отвечает методом, путём и размером полученного тела
private final class EchoServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "echo-server")
    private let lock = NSLock()
    private var count = 0
    private var hanging: [NWConnection] = []

    var url: URL { URL(string: "http://127.0.0.1:\(listener.port?.rawValue ?? 0)")! }
    var requestCount: Int { lock.withLock { count } }

    static func start() async throws -> EchoServer {
        let server = EchoServer(listener: try NWListener(using: .tcp, on: .any))
        await withCheckedContinuation { continuation in
            server.listener.stateUpdateHandler = { state in
                guard case .ready = state else { return }
                server.listener.stateUpdateHandler = nil
                continuation.resume()
            }
            server.listener.newConnectionHandler = { connection in
                connection.start(queue: server.queue)
                server.receive(connection, Data())
            }
            server.listener.start(queue: server.queue)
        }
        return server
    }

    private init(listener: NWListener) {
        self.listener = listener
    }

    func stop() {
        listener.cancel()
        queue.sync { hanging.forEach { $0.cancel() } }
    }

    private func receive(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, isComplete, _ in
            let buffer = buffer + (data ?? Data())
            switch MCPRequestParser.parse(buffer, maxBodySize: 10_000_000) {
            case .complete(let request): self.reply(to: request, on: connection)
            case .incomplete where !isComplete: self.receive(connection, buffer)
            default: connection.cancel()
            }
        }
    }

    private func reply(to request: MCPHTTPRequest, on connection: NWConnection) {
        lock.withLock { count += 1 }
        let response: MCPHTTPResponse
        switch request.path {
        case "/hang":
            hanging.append(connection)
            return
        case "/redirect":
            response = MCPHTTPResponse(statusCode: 302, statusText: "Found", headers: ["Location": "/target"], body: nil)
        default:
            let text = "\(request.method) \(request.path) \(request.body?.count ?? 0)"
            response = MCPHTTPResponse(
                statusCode: 200, statusText: "OK", headers: ["Content-Type": "text/plain"], body: Data(text.utf8)
            )
        }
        connection.send(content: response.serialize(), completion: .contentProcessed { _ in connection.cancel() })
    }
}
