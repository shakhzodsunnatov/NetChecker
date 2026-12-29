import Foundation

/// Отправляет запросы из редактора. Они перехватываются так же, как запросы приложения,
/// поэтому моки и выбранный сервер действуют и на них.
@MainActor
public enum RequestSender {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.addNetCheckerProtocol()
        return URLSession(configuration: configuration)
    }()

    /// Отправить запрос. Ответ появится в `TrafficStore`.
    /// - Returns: идентификатор будущей записи
    @discardableResult
    public static func send(_ request: URLRequest) -> UUID {
        let id = UUID()
        session.dataTask(with: NetCheckerURLProtocol.assign(recordID: id, to: request)).resume()
        return id
    }
}
