import Foundation

/// Тайминги сетевого запроса
public struct RequestTimings: Codable, Sendable, Hashable {
    /// DNS lookup time
    public var dnsLookup: TimeInterval

    /// TCP connection time
    public var tcpConnect: TimeInterval

    /// TLS handshake time (HTTPS only)
    public var tlsHandshake: TimeInterval?

    /// Time to send request
    public var requestSend: TimeInterval

    /// Time waiting for first byte (TTFB)
    public var serverWait: TimeInterval

    /// Time to receive response
    public var responseReceive: TimeInterval

    /// Total request duration
    public var total: TimeInterval

    /// Was connection reused (keep-alive)
    public var connectionReused: Bool

    /// Was proxy used
    public var proxyConnection: Bool

    /// Протокол: `h2`, `h3`, `http/1.1`
    public var protocolName: String?

    /// Версия TLS
    public var tlsVersion: String?

    /// Адрес сервера вместе с портом
    public var remoteAddress: String?

    // MARK: - Initialization

    public init(
        dnsLookup: TimeInterval = 0,
        tcpConnect: TimeInterval = 0,
        tlsHandshake: TimeInterval? = nil,
        requestSend: TimeInterval = 0,
        serverWait: TimeInterval = 0,
        responseReceive: TimeInterval = 0,
        total: TimeInterval = 0,
        connectionReused: Bool = false,
        proxyConnection: Bool = false,
        protocolName: String? = nil,
        tlsVersion: String? = nil,
        remoteAddress: String? = nil
    ) {
        self.dnsLookup = dnsLookup
        self.tcpConnect = tcpConnect
        self.tlsHandshake = tlsHandshake
        self.requestSend = requestSend
        self.serverWait = serverWait
        self.responseReceive = responseReceive
        self.total = total
        self.connectionReused = connectionReused
        self.proxyConnection = proxyConnection
        self.protocolName = protocolName
        self.tlsVersion = tlsVersion
        self.remoteAddress = remoteAddress
    }

    /// Создать из метрик URLSession
    public init(from metrics: URLSessionTaskTransactionMetrics) {
        func interval(_ start: Date?, _ end: Date?) -> TimeInterval? {
            guard let start, let end else { return nil }
            return max(0, end.timeIntervalSince(start))
        }

        let tls = interval(metrics.secureConnectionStartDate, metrics.secureConnectionEndDate)
        // connectEnd включает TLS-рукопожатие, поэтому вычитаем его из времени соединения
        let connect = interval(metrics.connectStartDate, metrics.connectEndDate) ?? 0
        let address = metrics.remoteAddress.map { host in
            metrics.remotePort.map { "\(host):\($0)" } ?? host
        }

        self.init(
            dnsLookup: interval(metrics.domainLookupStartDate, metrics.domainLookupEndDate) ?? 0,
            tcpConnect: max(0, connect - (tls ?? 0)),
            tlsHandshake: tls,
            requestSend: interval(metrics.requestStartDate, metrics.requestEndDate) ?? 0,
            serverWait: interval(metrics.requestEndDate, metrics.responseStartDate) ?? 0,
            responseReceive: interval(metrics.responseStartDate, metrics.responseEndDate) ?? 0,
            total: interval(metrics.fetchStartDate, metrics.responseEndDate) ?? 0,
            connectionReused: metrics.isReusedConnection,
            proxyConnection: metrics.isProxyConnection,
            protocolName: metrics.networkProtocolName,
            tlsVersion: metrics.negotiatedTLSProtocolVersion.map(Self.tlsVersionString),
            remoteAddress: address
        )
    }

    private static func tlsVersionString(_ version: tls_protocol_version_t) -> String {
        switch version {
        case .TLSv10: return "TLS 1.0"
        case .TLSv11: return "TLS 1.1"
        case .TLSv12: return "TLS 1.2"
        case .TLSv13: return "TLS 1.3"
        case .DTLSv10: return "DTLS 1.0"
        case .DTLSv12: return "DTLS 1.2"
        @unknown default: return "TLS"
        }
    }

    // MARK: - Computed Properties

    /// Время до первого байта (DNS + TCP + TLS + отправка + ожидание)
    public var timeToFirstByte: TimeInterval {
        dnsLookup + tcpConnect + (tlsHandshake ?? 0) + requestSend + serverWait
    }
}
