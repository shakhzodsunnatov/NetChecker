import SwiftUI

/// Короткие сообщения о результате, например «скопировано»
@MainActor
final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()

    struct Toast: Equatable {
        let id = UUID()
        let message: String
        let systemImage: String
    }

    @Published private(set) var toast: Toast?

    private init() {}

    func show(_ message: String, systemImage: String) {
        let toast = Toast(message: message, systemImage: systemImage)
        self.toast = toast
        #if canImport(UIKit)
        UIAccessibility.post(notification: .announcement, argument: message)
        #endif
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if self.toast == toast { self.toast = nil }
        }
    }
}

extension View {
    /// Показывать сообщения поверх этого экрана
    func toasts() -> some View {
        modifier(ToastModifier())
    }
}

private struct ToastModifier: ViewModifier {
    @ObservedObject private var center = ToastCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let toast = center.toast {
                    Label(toast.message, systemImage: toast.systemImage)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.primary.opacity(0.1)))
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
                        .padding(.top, 8)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                        .id(toast.id)
                        .allowsHitTesting(false)
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.85), value: center.toast)
    }
}
