#if canImport(UIKit)
import Combine
import NetCheckerTrafficCore
import UIKit

/// Кнопка поверх приложения, которая открывает инспектор.
///
/// Живёт в отдельном окне размером с саму кнопку, поэтому не перехватывает касания приложения
/// и не влияет на его строку состояния.
@MainActor
final class FloatingButton {
    /// Показывать ли кнопку
    var isEnabled = false {
        didSet { update() }
    }

    /// Пока инспектор открыт, кнопка спрятана
    var isInspectorOpen = false {
        didSet {
            seenAt = Date()
            errorCount = 0
            update()
        }
    }

    private var window: FloatingButtonWindow?
    private var subscriptions: Set<AnyCancellable> = []

    /// Ошибки, случившиеся после этого момента, показываются на кнопке
    private var seenAt = Date()
    private var errorCount = 0

    init() {
        NotificationCenter.default.publisher(for: UIScene.didActivateNotification)
            .sink { [weak self] _ in self?.update() }
            .store(in: &subscriptions)

        TrafficStore.shared.$records
            .throttle(for: .milliseconds(500), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] records in self?.countErrors(in: records) }
            .store(in: &subscriptions)
    }

    private func countErrors(in records: [TrafficRecord]) {
        guard isEnabled, !isInspectorOpen else { return }
        errorCount = records.reduce(0) { $1.isError && $1.timestamp >= seenAt ? $0 + 1 : $0 }
        window?.show(errorCount: errorCount)
    }

    private func update() {
        guard isEnabled else {
            window?.isHidden = true
            window = nil
            return
        }
        if window == nil, let scene = UIApplication.shared.activeScene {
            window = FloatingButtonWindow(windowScene: scene)
        }
        window?.isHidden = isInspectorOpen
        window?.show(errorCount: errorCount)
    }
}
#endif
