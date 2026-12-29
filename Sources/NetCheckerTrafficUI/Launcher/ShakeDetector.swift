#if canImport(UIKit)
import UIKit

/// Сообщает о встряхивании устройства.
///
/// Метод `UIWindow` подменяется в рантайме, а не переопределяется в расширении: иначе NetChecker
/// и приложение, у которого есть своё расширение, перекрывали бы друг друга.
@MainActor
enum ShakeDetector {
    private static var onShake: (() -> Void)?

    static func install(_ handler: @escaping () -> Void) {
        let isInstalled = onShake != nil
        onShake = handler
        guard !isInstalled else { return }

        let selector = #selector(UIResponder.motionEnded(_:with:))
        guard let method = class_getInstanceMethod(UIWindow.self, selector) else { return }
        typealias Original = @convention(c) (UIWindow, Selector, UIEvent.EventSubtype, UIEvent?) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Original.self)

        let replacement: @convention(block) (UIWindow, UIEvent.EventSubtype, UIEvent?) -> Void = { window, motion, event in
            if motion == .motionShake { MainActor.assumeIsolated { onShake?() } }
            original(window, selector, motion, event)
        }
        class_replaceMethod(
            UIWindow.self, selector, imp_implementationWithBlock(replacement), method_getTypeEncoding(method)
        )
    }
}
#endif
