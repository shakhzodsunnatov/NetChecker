#if canImport(UIKit)
import SwiftUI

/// Окно инспектора поверх приложения.
///
/// Своё окно нужно, чтобы не занимать очередь показа приложения: пока инспектор открыт, оно может
/// показать свой экран или алерт, и ничего не потеряется.
@MainActor
final class InspectorWindow: NSObject, UIAdaptivePresentationControllerDelegate {
    private var window: UIWindow?
    private weak var previousKeyWindow: UIWindow?
    private var onClose: (() -> Void)?

    var isOpen: Bool { window != nil }

    /// - Returns: `false`, если у приложения ещё нет активной сцены
    func open(onClose: @escaping () -> Void) -> Bool {
        guard window == nil, let scene = UIApplication.shared.activeScene else { return false }
        self.onClose = onClose
        previousKeyWindow = scene.keyWindow

        let root = UIViewController()
        root.view.backgroundColor = .clear
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .netChecker
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window

        let inspector = UIHostingController(rootView: NetCheckerView(onClose: { [weak self] in self?.close() }))
        inspector.presentationController?.delegate = self
        root.present(inspector, animated: true)
        return true
    }

    func close() {
        guard let root = window?.rootViewController else { return }
        root.dismiss(animated: true) { [weak self] in self?.tearDown() }
    }

    /// Пользователь смахнул экран вниз
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        tearDown()
    }

    private func tearDown() {
        guard let window else { return }
        window.isHidden = true
        window.rootViewController = nil
        self.window = nil
        previousKeyWindow?.makeKey()
        onClose?()
        onClose = nil
    }
}

extension UIWindow.Level {
    /// Выше экранов и алертов приложения, ниже клавиатуры
    static let netChecker = UIWindow.Level(UIWindow.Level.alert.rawValue + 1)
}

@MainActor
extension UIApplication {
    /// Сцена, с которой сейчас работает пользователь
    var activeScene: UIWindowScene? {
        let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }.filter { $0.session.role == .windowApplication }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
    }

    /// Самый верхний экран активного окна
    var topViewController: UIViewController? {
        var top = activeScene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
#endif
