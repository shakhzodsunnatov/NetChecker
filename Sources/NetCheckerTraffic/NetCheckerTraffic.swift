/// Ядро NetChecker: перехват и хранение трафика, моки, серверы, фиче-флаги, MCP-сервер.
///
/// Приложению обычно нужен модуль `NetCheckerTraffic` — он включает это ядро и интерфейс:
/// ```swift
/// import NetCheckerTraffic
///
/// @main
/// struct MyApp: App {
///     init() {
///         NetChecker.start()
///     }
/// }
/// ```

@_exported import struct Foundation.URL
@_exported import struct Foundation.Data
@_exported import struct Foundation.Date
@_exported import struct Foundation.UUID
@_exported import struct Foundation.TimeInterval
