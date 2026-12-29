import SwiftUI

// Различия iOS и macOS собраны здесь, чтобы экраны не состояли из `#if`

extension ToolbarItemPlacement {
    static var inspectorLeading: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .navigation
        #endif
    }

    static var inspectorTrailing: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }

    static var inspectorBottom: ToolbarItemPlacement {
        #if os(iOS)
        .bottomBar
        #else
        .primaryAction
        #endif
    }
}

extension View {
    func inlineTitle(_ title: String) -> some View {
        #if os(iOS)
        navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        #else
        navigationTitle(title)
        #endif
    }

    /// Поле для кода: адреса, заголовков, JSON. Ничего не исправляется и не пишется с большой буквы.
    func codeInput() -> some View {
        #if os(iOS)
        autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.asciiCapable)
        #else
        autocorrectionDisabled()
        #endif
    }

    /// Список с небольшими промежутками между разделами, чтобы на экран помещалось больше
    @ViewBuilder
    func compactSections() -> some View {
        #if os(iOS)
        if #available(iOS 17, *) {
            listSectionSpacing(16).contentMargins(.top, 8, for: .scrollContent)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Поиск, который всегда виден над списком
    func pinnedSearch(text: Binding<String>, prompt: String) -> some View {
        #if os(iOS)
        searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        #else
        searchable(text: text, prompt: prompt)
        #endif
    }
}

/// Закрывает инспектор. `nil`, если он встроен в экран приложения.
private struct CloseInspectorKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

extension EnvironmentValues {
    var closeInspector: (@MainActor () -> Void)? {
        get { self[CloseInspectorKey.self] }
        set { self[CloseInspectorKey.self] = newValue }
    }
}

/// Кнопка «закрыть» на первом экране каждой вкладки
struct CloseInspectorButton: ToolbarContent {
    @Environment(\.closeInspector) private var close

    var body: some ToolbarContent {
        ToolbarItem(placement: .inspectorLeading) {
            if let close {
                Button("Close", action: close).keyboardShortcut(.cancelAction)
            }
        }
    }
}
