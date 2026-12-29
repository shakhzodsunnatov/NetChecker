import Foundation
import Network

/// MCP-сервер для приёма структурированных логов от AI-инструментов
@MainActor
public final class MCPServer: ObservableObject {
    // MARK: - Singleton

    /// Общий экземпляр
    public static let shared = MCPServer()

    // MARK: - Published Properties

    /// Запущен ли сервер
    @Published public private(set) var isRunning: Bool = false

    /// Порт сервера
    @Published public private(set) var port: UInt16 = 9876

    /// Количество обработанных запросов
    @Published public private(set) var requestCount: Int = 0

    /// Ошибка (если есть)
    @Published public private(set) var lastError: String?

    /// Активные подключения
    @Published public private(set) var activeConnections: Int = 0

    /// IP-адрес устройства в Wi-Fi сети
    @Published public private(set) var deviceIP: String = "localhost"

    // MARK: - Private Properties

    private var listener: NWListener?
    private var configuration = MCPConfiguration()
    private let router = MCPRouter()
    private let queue = DispatchQueue(label: "com.netchecker.mcp", qos: .utility)

    private init() {}

    // MARK: - Public Methods

    /// Адрес сервера в локальной сети
    public var connectionURL: String {
        "http://\(deviceIP):\(port)"
    }

    /// Запустить сервер
    public func start(configuration: MCPConfiguration = MCPConfiguration()) {
        guard listener == nil else { return }
        self.configuration = configuration
        port = configuration.port
        deviceIP = Self.detectWiFiIP()
        lastError = nil

        guard let endpointPort = NWEndpoint.Port(rawValue: port) else {
            lastError = "Invalid port \(port)"
            return
        }
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let listener = try NWListener(using: parameters, on: endpointPort)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                Task { @MainActor in
                    // Состояние старого listener не должно влиять на новый
                    guard let self, let listener, self.listener === listener else { return }
                    self.handleListenerState(state)
                }
            }
            let limit = configuration.maxPayloadSize
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection, maxBodySize: limit)
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Остановить сервер, в том числе ещё не успевший запуститься
    public func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        activeConnections = 0
    }

    // MARK: - Соединения

    private func handleListenerState(_ state: NWListener.State) {
        switch state {
        case .ready:
            isRunning = true
            print("[NetChecker MCP] Listening on \(connectionURL). Set NETCHECKER_URL to this address in .mcp.json")
        case .waiting(let error):
            lastError = error.localizedDescription
        case .failed(let error):
            // Порт занят или сеть пропала. Повторный запуск — за пользователем: переключатель на экране MCP.
            stop()
            lastError = error.localizedDescription
        default:
            break
        }
    }

    private nonisolated func accept(_ connection: NWConnection, maxBodySize: Int) {
        Task { @MainActor in self.activeConnections += 1 }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.receive(on: connection, buffer: Data(), maxBodySize: maxBodySize)
            case .failed:
                connection.cancel()
            case .cancelled:
                connection.stateUpdateHandler = nil
                Task { @MainActor in
                    guard let self else { return }
                    self.activeConnections = max(0, self.activeConnections - 1)
                }
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    /// Запрос может прийти несколькими частями, поэтому они накапливаются, пока запрос не соберётся целиком
    private nonisolated func receive(on connection: NWConnection, buffer: Data, maxBodySize: Int) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, error == nil else {
                connection.cancel()
                return
            }
            var buffer = buffer
            if let data { buffer.append(data) }

            switch MCPRequestParser.parse(buffer, maxBodySize: maxBodySize) {
            case .complete(let request):
                Task { @MainActor in
                    self.requestCount += 1
                    self.send(await self.respond(to: request), on: connection)
                }
            case .invalid(let response):
                self.send(response, on: connection)
            case .incomplete where isComplete:
                self.send(.error("Incomplete HTTP request"), on: connection)
            case .incomplete:
                self.receive(on: connection, buffer: buffer, maxBodySize: maxBodySize)
            }
        }
    }

    private func respond(to request: MCPHTTPRequest) async -> MCPHTTPResponse {
        if let refusal = Self.refusal(for: request, token: configuration.token) { return refusal }
        return await router.handle(request)
    }

    /// Сервер умеет выполнять запросы от имени приложения, поэтому сайтам, открытым в браузере той же сети,
    /// доступ к нему закрыт
    static func refusal(for request: MCPHTTPRequest, token: String?) -> MCPHTTPResponse? {
        guard request.headers["origin"] == nil else {
            return .error("Requests from web pages are not allowed", statusCode: 403)
        }
        // Сайт может направить на это устройство собственный домен, тогда заголовка Origin не будет
        let host = URLComponents(string: "http://" + (request.headers["host"] ?? "localhost"))?.host ?? ""
        let isAddress = !host.contains { $0.isLetter } || host.contains(":")
        guard isAddress || host == "localhost" || host.hasSuffix(".local") else {
            return .error("Unknown host \(host)", statusCode: 403)
        }
        if let token, request.headers["authorization"] != "Bearer \(token)" {
            return .error("Missing or wrong token", statusCode: 401)
        }
        return nil
    }

    private nonisolated func send(_ response: MCPHTTPResponse, on connection: NWConnection) {
        connection.send(content: response.serialize(), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - Wi-Fi IP

    /// Определить IP устройства в Wi-Fi сети (en0)
    static func detectWiFiIP() -> String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "localhost" }
        defer { freeifaddrs(ifaddr) }

        var fallback = "localhost"
        var current: UnsafeMutablePointer<ifaddrs>? = first

        while let addr = current {
            let flags = Int32(addr.pointee.ifa_flags)
            if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0,
               addr.pointee.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr.pointee.ifa_addr,
                               socklen_t(addr.pointee.ifa_addr.pointee.sa_len),
                               &hostname, socklen_t(hostname.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    let name = String(cString: addr.pointee.ifa_name)
                    if name == "en0" { return ip }
                    if fallback == "localhost" { fallback = ip }
                }
            }
            current = addr.pointee.ifa_next
        }
        return fallback
    }
}
