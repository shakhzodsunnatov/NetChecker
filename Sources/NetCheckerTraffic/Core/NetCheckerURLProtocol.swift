import Foundation
import os

/// Перехватывает HTTP/HTTPS запросы приложения.
///
/// Решение о моке и окружении принимается прямо на потоке загрузки: запрос не ждёт главный поток.
/// Запись в `TrafficStore` уходит на главный поток отдельно.
public final class NetCheckerURLProtocol: URLProtocol, @unchecked Sendable {
    // MARK: - Общее состояние

    private struct Shared: Sendable {
        var isIntercepting = false
        var configuration = InterceptorConfiguration.default
        var filter = InterceptionFilter(.default)
    }

    private static let handledKey = "NetCheckerHandled"
    private static let recordIDKey = "NetCheckerRecordID"
    private static let shared = OSAllocatedUnfairLock(initialState: Shared())

    /// Одна сессия на все запросы: соединения переиспользуются, как и без NetChecker.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.protocolClasses = []
        // Ограничение на число соединений задаёт сессия приложения, здесь оно не должно мешать
        configuration.httpMaximumConnectionsPerHost = 32
        return URLSession(configuration: configuration)
    }()

    static func setIntercepting(_ enabled: Bool) {
        shared.withLock { $0.isIntercepting = enabled }
    }

    /// Запрос, запись которого получит заданный идентификатор
    static func assign(recordID: UUID, to request: URLRequest) -> URLRequest {
        guard let mutable = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else { return request }
        URLProtocol.setProperty(recordID.uuidString, forKey: recordIDKey, in: mutable)
        return mutable as URLRequest
    }

    static func updateConfiguration(_ configuration: InterceptorConfiguration) {
        let filter = InterceptionFilter(configuration)
        shared.withLock {
            $0.configuration = configuration
            $0.filter = filter
        }
    }

    // MARK: - Состояние запроса

    private struct State {
        /// Загрузку остановили: приложению больше ничего не отправляем
        var isStopped = false
        /// Итог уже записан в `TrafficStore`
        var isRecorded = false
        var task: URLSessionDataTask?
        var delayed: DispatchWorkItem?
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private var recordID = UUID()
    private var startedAt = Date()
    private var configuration = InterceptorConfiguration.default
    private var clientRunLoop: CFRunLoop?
    private var clientMode: CFRunLoopMode = .defaultMode

    // Меняются только в очереди делегата сессии
    private var response: HTTPURLResponse?
    private var body = Data()
    private var bodySize: Int64 = 0
    private var metrics: URLSessionTaskTransactionMetrics?

    // MARK: - URLProtocol

    public override class func canInit(with request: URLRequest) -> Bool {
        guard URLProtocol.property(forKey: handledKey, in: request) == nil else { return false }
        let (isIntercepting, filter) = shared.withLock { ($0.isIntercepting, $0.filter) }
        return isIntercepting && filter.allows(request)
    }

    public override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    public override func startLoading() {
        startedAt = Date()
        if let id = URLProtocol.property(forKey: Self.recordIDKey, in: request) as? String {
            recordID = UUID(uuidString: id) ?? recordID
        }
        configuration = Self.shared.withLock { $0.configuration }
        clientRunLoop = CFRunLoopGetCurrent()
        clientMode = CFRunLoopCopyCurrentMode(clientRunLoop) ?? .defaultMode

        let request = self.request
        guard request.httpBody == nil, let stream = request.httpBodyStream else {
            begin(request)
            return
        }
        // Тело приходит потоком, даже если приложение задало `httpBody`. Прочитать поток можно один раз,
        // и чтение может ждать данных, поэтому поток загрузки не занимаем.
        DispatchQueue.global(qos: .userInitiated).async {
            var request = request
            request.httpBody = Self.readAll(stream)
            self.begin(request)
        }
    }

    public override func stopLoading() {
        let (task, delayed) = state.withLockUnchecked { state in
            state.isStopped = true
            defer {
                state.task = nil
                state.delayed = nil
            }
            return (state.task, state.delayed)
        }
        task?.cancel()
        delayed?.cancel()

        // Если итога ещё нет, приложение отменило запрос или его таймаут истёк раньше нашего
        let timedOut = Date().timeIntervalSince(startedAt) >= request.timeoutInterval
        record(.failure(URLError(timedOut ? .timedOut : .cancelled)))
    }

    // MARK: - Загрузка

    private func begin(_ original: URLRequest) {
        let (request, environment) = EnvironmentRewriter.shared.apply(to: original)
        addRecord(for: request, environment: environment)

        guard let mock = MockMatcher.shared.match(request) else {
            load(request)
            return
        }
        switch mock.action {
        case .respond(let response):
            after(response.delay ?? 0) { self.finish(with: response, rule: mock.ruleName) }
        case .error(let error):
            after(0) { self.fail(with: error.nsError, rule: mock.ruleName) }
        case .delay(let seconds):
            after(seconds) { self.load(request) }
        case .passthrough:
            load(request)
        }
    }

    private func load(_ request: URLRequest) {
        let task = Self.session.dataTask(with: Self.markHandled(request))
        task.delegate = self
        let isStopped = state.withLockUnchecked { state in
            if !state.isStopped { state.task = task }
            return state.isStopped
        }
        if !isStopped { task.resume() }
    }

    private func after(_ delay: TimeInterval, _ block: @escaping () -> Void) {
        let item = DispatchWorkItem(block: block)
        let isStopped = state.withLockUnchecked { state in
            if !state.isStopped { state.delayed = item }
            return state.isStopped
        }
        guard !isStopped else { return }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + max(0, delay), execute: item)
    }

    private func finish(with mock: MockResponse, rule: String) {
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url, statusCode: mock.statusCode, httpVersion: "HTTP/1.1", headerFields: mock.headers
              ) else {
            fail(with: URLError(.badServerResponse), rule: rule)
            return
        }
        record(.success(ResponseData(from: response, body: mock.body)), mockName: rule)
        deliver { `protocol`, client in
            client.urlProtocol(`protocol`, didReceive: response, cacheStoragePolicy: .notAllowed)
            if let body = mock.body { client.urlProtocol(`protocol`, didLoad: body) }
            client.urlProtocolDidFinishLoading(`protocol`)
        }
    }

    private func fail(with error: Error, rule: String? = nil) {
        record(.failure(error), mockName: rule)
        deliver { $1.urlProtocol($0, didFailWithError: error) }
    }

    /// Ответы приложению отправляются на том же потоке, на котором началась загрузка: этого требует `URLProtocol`.
    private func deliver(_ block: @escaping (NetCheckerURLProtocol, URLProtocolClient) -> Void) {
        guard let clientRunLoop else { return }
        CFRunLoopPerformBlock(clientRunLoop, clientMode.rawValue) {
            guard let client = self.client, !self.state.withLockUnchecked({ $0.isStopped }) else { return }
            block(self, client)
        }
        CFRunLoopWakeUp(clientRunLoop)
    }

    // MARK: - Запись

    private func addRecord(for request: URLRequest, environment: String?) {
        guard let url = request.url else { return }
        var data = RequestData(from: request)
        if !configuration.captureRequestBody || data.bodySize > configuration.maxBodySizeToCapture {
            data.body = nil
        }
        var metadata = TrafficMetadata(from: url)
        metadata.environmentName = environment

        let record = TrafficRecord(id: recordID, timestamp: startedAt, request: data, metadata: metadata)
        onStore { $0.add(record) }
    }

    private func record(_ result: Result<ResponseData, Error>, mockName: String? = nil) {
        let isFirst = state.withLockUnchecked { state in
            defer { state.isRecorded = true }
            return !state.isRecorded
        }
        guard isFirst else { return }

        let (id, date) = (recordID, Date())
        let timings = metrics.map(RequestTimings.init(from:))
        onStore { store in
            store.update(id: id) { record in
                record.metadata.mockName = mockName
                switch result {
                case .success(let response): record.complete(with: response, timings: timings, at: date)
                case .failure(let error): record.fail(with: error, timings: timings, at: date)
                }
            }
        }
    }

    /// Очередь главного потока сохраняет порядок: запись сначала добавляется, потом обновляется
    private func onStore(_ block: @escaping @MainActor (TrafficStore) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { block(TrafficStore.shared) }
        }
    }

    // MARK: - Helpers

    private static func markHandled(_ request: URLRequest) -> URLRequest {
        guard let marked = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else { return request }
        URLProtocol.setProperty(true, forKey: handledKey, in: marked)
        return marked as URLRequest
    }

    private static func readAll(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return result }
            result.append(buffer, count: count)
        }
    }
}

// MARK: - URLSessionDataDelegate

extension NetCheckerURLProtocol: URLSessionDataDelegate {
    public func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        self.response = response as? HTTPURLResponse
        deliver { $1.urlProtocol($0, didReceive: response, cacheStoragePolicy: .notAllowed) }
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        bodySize += Int64(data.count)
        if configuration.captureResponseBody, bodySize <= configuration.maxBodySizeToCapture {
            body.append(data)
        } else {
            body = Data()
        }
        deliver { $1.urlProtocol($0, didLoad: data) }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        self.metrics = metrics.transactionMetrics.last
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            fail(with: error)
            return
        }
        guard let response else {
            fail(with: URLError(.badServerResponse))
            return
        }
        let isCaptured = configuration.captureResponseBody && bodySize <= configuration.maxBodySizeToCapture
        var data = ResponseData(
            from: response,
            body: isCaptured ? body : nil,
            isFromCache: metrics?.resourceFetchType == .localCache
        )
        data.bodySize = bodySize
        record(.success(data))
        deliver { $1.urlProtocolDidFinishLoading($0) }
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let fromURL = response.url, let toURL = request.url {
            let hop = RedirectHop(
                fromURL: fromURL,
                toURL: toURL,
                statusCode: response.statusCode,
                headers: response.allHeaderFields as? [String: String] ?? [:]
            )
            let id = recordID
            onStore { $0.update(id: id) { $0.redirects.append(hop) } }
        }
        completionHandler(Self.markHandled(request))
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = space.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        if EnvironmentRewriter.shared.trustsAnyCertificate(of: space.host) {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        // Режим мог измениться после старта запроса, поэтому берём текущий
        let mode = Self.shared.withLock { $0.configuration.ssl.trustMode }
        switch mode.decision(for: space.host, trust: trust) {
        case true?: completionHandler(.useCredential, URLCredential(trust: trust))
        case false?: completionHandler(.cancelAuthenticationChallenge, nil)
        case nil: completionHandler(.performDefaultHandling, nil)
        }
    }
}
