import Combine
import SwiftUI

/// Открывает инспектор: по встряхиванию, кнопкой поверх приложения или из кода
@MainActor
final class InspectorLauncher {
    static let shared = InspectorLauncher()

    private var subscriptions: Set<AnyCancellable> = []

    private init() {}

    /// Уведомление, которым NetChecker 1.x сообщал о встряхивании. Приложения отправляют его и сами,
    /// например по сочетанию клавиш в симуляторе.
    private static let legacyNotification = Notification.Name("NetCheckerDeviceDidShake")

    func install() {
        guard subscriptions.isEmpty else { return }
        NotificationCenter.default.publisher(for: Self.legacyNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.show() }
            .store(in: &subscriptions)

        #if canImport(UIKit)
        ShakeDetector.install { [weak self] in
            guard InspectorSettings.shared.launchers.contains(.shake) else { return }
            self?.show()
        }
        InspectorSettings.shared.$launchers
            .map { $0.contains(.button) }
            .removeDuplicates()
            .sink { [button] in button.isEnabled = $0 }
            .store(in: &subscriptions)
        #endif
    }

    #if canImport(UIKit)
    private let button = FloatingButton()
    private let window = InspectorWindow()

    func show() {
        guard !window.isOpen else { return }
        guard window.open(onClose: { [button] in button.isInspectorOpen = false }) else { return }
        button.isInspectorOpen = true
    }

    func hide() {
        window.close()
    }
    #else
    private var window: NSWindow?

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    func hide() {
        window?.close()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: NetCheckerView()))
        window.title = "NetChecker"
        window.setContentSize(NSSize(width: 520, height: 720))
        window.isReleasedWhenClosed = false
        return window
    }
    #endif
}
