import Foundation
import Combine

public extension Notification.Name {
    /// Выбран другой сервер. `object` — `EnvironmentStore`.
    ///
    /// Токен старого сервера новому не подойдёт: в ответ приложению обычно стоит выйти из аккаунта
    /// и сбросить кэш.
    static let netCheckerEnvironmentDidChange = Notification.Name("NetCheckerEnvironmentDidChange")
}

/// Группы серверов и выбранный сервер каждой группы
@MainActor
public final class EnvironmentStore: ObservableObject {
    public static let shared = EnvironmentStore()

    /// Группы из кода вместе с серверами, добавленными в интерфейсе
    @Published public private(set) var groups: [EnvironmentGroup] = []

    /// Выбранные серверы: название группы → название сервера. Если группы здесь нет, приложение работает
    /// со своим сервером и запросы не меняются.
    @Published public private(set) var selection: [String: String] = [:]

    private struct Saved: Codable {
        var selection: [String: String] = [:]
        /// Серверы, добавленные в интерфейсе: название группы → серверы
        var custom: [String: [ServerEnvironment]] = [:]
    }

    private static let key = "NetCheckerServerEnvironments"

    private let defaults: UserDefaults
    private let rewriter: EnvironmentRewriter
    private var registered: [EnvironmentGroup] = []
    private var custom: [String: [ServerEnvironment]] = [:]

    init(defaults: UserDefaults = .standard, rewriter: EnvironmentRewriter = .shared) {
        self.defaults = defaults
        self.rewriter = rewriter
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            selection = saved.selection
            custom = saved.custom
        }
        rebuild()
    }

    // MARK: - Настройка из кода

    /// Зарегистрировать группы. Вызывайте при каждом запуске до первых запросов: выбранный сервер
    /// и серверы, добавленные в интерфейсе, сохраняются.
    public func register(_ groups: [EnvironmentGroup]) {
        let names = Set(groups.map(\.name))
        registered = registered.filter { !names.contains($0.name) } + groups
        rebuild()
    }

    // MARK: - Выбор

    /// Выбранный сервер группы. `nil` — приложение работает со своим сервером.
    public func selectedEnvironment(in group: String) -> ServerEnvironment? {
        guard let name = selection[group] else { return nil }
        return groups.first { $0.name == group }?.environments.first { $0.name == name }
    }

    /// Переключить группу на сервер. `nil` возвращает собственный сервер приложения.
    public func select(_ environment: String?, in group: String) {
        guard selection[group] != environment else { return }
        selection[group] = environment
        rebuild()
        save()
        NotificationCenter.default.post(name: .netCheckerEnvironmentDidChange, object: self)
    }

    // MARK: - Серверы из интерфейса

    /// Добавлен ли сервер в интерфейсе, а не в коде
    public func isCustom(_ environment: String, in group: String) -> Bool {
        custom[group]?.contains { $0.name == environment } ?? false
    }

    /// Добавить сервер в группу или заменить сервер с тем же названием, добавленный раньше
    public func saveCustom(_ environment: ServerEnvironment, in group: String) {
        var environments = custom[group] ?? []
        if let index = environments.firstIndex(where: { $0.name == environment.name }) {
            environments[index] = environment
        } else {
            environments.append(environment)
        }
        custom[group] = environments
        rebuild()
        save()
    }

    /// Удалить сервер, добавленный в интерфейсе
    public func removeCustom(_ environment: String, in group: String) {
        custom[group]?.removeAll { $0.name == environment }
        if custom[group]?.isEmpty == true { custom[group] = nil }
        if selection[group] == environment { select(nil, in: group) }
        rebuild()
        save()
    }

    // MARK: - Для кода приложения

    // Статические, потому что сетевой код работает в фоне, а `shared` доступен только на главном потоке.

    /// Адрес с учётом выбранного сервера. Обычные запросы перенаправляются сами, а этот метод нужен там,
    /// где NetChecker их не видит: `WebSocket`, `WKWebView`, фоновые загрузки. Работает на любом потоке.
    public nonisolated static func resolve(_ url: URL) -> URL {
        EnvironmentRewriter.shared.resolve(url)?.url ?? url
    }

    /// Переменная выбранного сервера. `nil`, если сервер не выбран или переменной нет. Работает на любом потоке.
    public nonisolated static func variable(_ key: String) -> String? {
        EnvironmentRewriter.shared.variable(key)
    }

    // MARK: - Private

    private func rebuild() {
        let registeredNames = Set(registered.map(\.name))
        let customOnly = custom.keys.filter { !registeredNames.contains($0) }.sorted()
            .map { EnvironmentGroup(name: $0, environments: []) }
        groups = (registered + customOnly).map { group in
            var group = group
            let names = Set(group.environments.map(\.name))
            group.environments += (custom[group.name] ?? []).filter { !names.contains($0.name) }
            return group
        }
        rewriter.update(groups.compactMap { group in
            selectedEnvironment(in: group.name).map {
                .init(environments: group.environments, additionalHosts: group.additionalHosts, target: $0)
            }
        })
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(Saved(selection: selection, custom: custom)), forKey: Self.key)
    }
}
