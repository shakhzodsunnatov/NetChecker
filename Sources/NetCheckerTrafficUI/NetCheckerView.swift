import SwiftUI
import NetCheckerTrafficCore

/// Инспектор целиком. Обычно его открывает `NetChecker.show()`, но можно и встроить в свой экран отладки:
/// ```swift
/// NavigationLink("Network") { NetCheckerView() }
/// ```
public struct NetCheckerView: View {
    private enum Tab: String {
        case requests, mocks, environment, settings
    }

    /// Инспектор открывается на той же вкладке, на которой его закрыли
    @AppStorage("NetCheckerTab") private var tab = Tab.requests

    private let onClose: (@MainActor () -> Void)?

    public init() {
        onClose = nil
    }

    init(onClose: @escaping @MainActor () -> Void) {
        self.onClose = onClose
    }

    public var body: some View {
        TabView(selection: $tab) {
            RequestsScreen()
                .tabItem { Label("Requests", systemImage: "list.bullet") }
                .tag(Tab.requests)
            MocksScreen()
                .tabItem { Label("Mocks", systemImage: "theatermasks") }
                .tag(Tab.mocks)
            EnvironmentScreen()
                .tabItem { Label("Environment", systemImage: "server.rack") }
                .tag(Tab.environment)
            SettingsScreen()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .environment(\.closeInspector, onClose)
        .toasts()
    }
}
