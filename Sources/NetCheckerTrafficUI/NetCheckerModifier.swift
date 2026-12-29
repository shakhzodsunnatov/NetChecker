import SwiftUI

public extension View {
    /// Запустить NetChecker вместе с этим экраном.
    ///
    /// То же, что `NetChecker.start(_:)`, но запросы, отправленные до появления экрана, не перехватываются.
    /// Если NetChecker уже запущен, модификатор ничего не меняет.
    /// - Parameter isEnabled: `false`, чтобы не запускать NetChecker, например в сборке для App Store
    func netChecker(
        _ configuration: NetCheckerConfiguration = NetCheckerConfiguration(),
        isEnabled: Bool = true
    ) -> some View {
        modifier(NetCheckerModifier(configuration: configuration, isEnabled: isEnabled))
    }

    /// Старое название `netChecker(_:isEnabled:)`
    @available(*, deprecated, renamed: "netChecker(_:isEnabled:)")
    func trafficInspector() -> some View {
        netChecker()
    }
}

private struct NetCheckerModifier: ViewModifier {
    @StateObject private var starter: Starter

    init(configuration: NetCheckerConfiguration, isEnabled: Bool) {
        _starter = StateObject(wrappedValue: Starter(configuration: configuration, isEnabled: isEnabled))
    }

    func body(content: Content) -> some View {
        content
    }

    /// SwiftUI создаёт модель один раз, до `onAppear` и `task` вложенных экранов
    @MainActor
    private final class Starter: ObservableObject {
        init(configuration: NetCheckerConfiguration, isEnabled: Bool) {
            if isEnabled { NetChecker.start(configuration) }
        }
    }
}
