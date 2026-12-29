#if canImport(UIKit)
import UIKit

/// Окно с кнопкой: перетаскивается пальцем и прилипает к ближайшему боковому краю
final class FloatingButtonWindow: UIWindow {
    private static let side: CGFloat = 60
    private static let margin: CGFloat = 6

    /// Место кнопки: край экрана и доля высоты, чтобы оно подходило и после поворота
    private struct Place: Codable {
        var isLeft = false
        var height: CGFloat = 0.72

        private static let key = "NetCheckerButtonPlace"

        static var saved: Place {
            UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Place.self, from: $0) } ?? Place()
        }

        func save() {
            UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
        }
    }

    private let content = FloatingButtonViewController()
    private var place = Place.saved
    private var grabOffset = CGPoint.zero
    private var geometry: NSKeyValueObservation?
    /// Клавиатура в координатах сцены: она выше любого окна приложения и закрыла бы кнопку собой
    private var keyboard = CGRect.null

    override init(windowScene: UIWindowScene) {
        super.init(windowScene: windowScene)
        frame.size = CGSize(width: Self.side, height: Self.side)
        windowLevel = .netChecker
        backgroundColor = .clear
        rootViewController = content
        center = restingPoint(for: place)

        content.button.addTarget(self, action: #selector(tapped), for: .touchUpInside)
        content.button.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged)))
        geometry = windowScene.observe(\.effectiveGeometry) { [weak self] _, _ in
            Task { @MainActor in self?.returnToPlace() }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardMoves), name: UIResponder.keyboardWillChangeFrameNotification, object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Кнопка не должна забирать клавиатуру у приложения
    override var canBecomeKey: Bool { false }

    func show(errorCount: Int) {
        content.show(errorCount: errorCount)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        returnToPlace()
    }

    // MARK: - Касания

    @objc private func tapped() {
        InspectorLauncher.shared.show()
    }

    @objc private func dragged(_ gesture: UIPanGestureRecognizer) {
        guard let space = windowScene?.coordinateSpace else { return }
        // Окно движется вместе с пальцем, поэтому считаем в координатах сцены, а не самого окна
        let finger = convert(gesture.location(in: self), to: space)
        switch gesture.state {
        case .began:
            grabOffset = CGPoint(x: finger.x - center.x, y: finger.y - center.y)
        case .changed:
            center = CGPoint(x: finger.x - grabOffset.x, y: finger.y - grabOffset.y)
        case .ended, .cancelled:
            settle(velocity: gesture.velocity(in: nil))
        default:
            break
        }
    }

    /// Долететь до края, к которому кнопку бросили
    private func settle(velocity: CGPoint) {
        let bounds = allowedArea
        let target = CGPoint(x: center.x + velocity.x * 0.12, y: center.y + velocity.y * 0.12)
        place.isLeft = target.x < bounds.midX
        place.height = bounds.height > 0 ? min(max((target.y - bounds.minY) / bounds.height, 0), 1) : 0
        place.save()

        let point = restingPoint(for: place)
        guard !UIAccessibility.isReduceMotionEnabled else {
            UIView.animate(withDuration: 0.2) { self.center = point }
            return
        }
        func relative(_ speed: CGFloat, _ distance: CGFloat) -> CGFloat {
            abs(distance) > 1 ? min(max(speed / distance, -20), 20) : 0
        }
        let spring = UISpringTimingParameters(
            dampingRatio: 0.82,
            initialVelocity: CGVector(
                dx: relative(velocity.x, point.x - center.x), dy: relative(velocity.y, point.y - center.y)
            )
        )
        let animator = UIViewPropertyAnimator(duration: 0.42, timingParameters: spring)
        animator.addAnimations { self.center = point }
        animator.startAnimation()
    }

    // MARK: - Место на экране

    @objc private func keyboardMoves(_ notification: Notification) {
        guard let windowScene, let info = notification.userInfo,
              let frame = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        keyboard = windowScene.coordinateSpace.convert(frame, from: windowScene.screen.coordinateSpace)
        let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval ?? 0.25
        UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.returnToPlace()
        }
    }

    private func returnToPlace() {
        guard content.button.gestureRecognizers?.contains(where: { $0.state == .changed }) != true else { return }
        center = restingPoint(for: place)
    }

    private func restingPoint(for place: Place) -> CGPoint {
        let area = allowedArea
        var point = CGPoint(x: place.isLeft ? area.minX : area.maxX, y: area.minY + area.height * place.height)
        // Выбранное место не меняем: когда клавиатура уйдёт, кнопка вернётся
        let half = Self.side / 2
        if keyboard.insetBy(dx: -half, dy: -half).contains(point) {
            point.y = max(area.minY, keyboard.minY - half)
        }
        return point
    }

    /// Где может находиться центр кнопки
    private var allowedArea: CGRect {
        guard let windowScene else { return .zero }
        // Отступы берём у окна приложения: у маленького окна своих отступов нет
        let app = windowScene.windows.first { !($0 is FloatingButtonWindow) }
        let insets = app?.safeAreaInsets ?? .zero
        let half = Self.side / 2 + Self.margin
        return windowScene.coordinateSpace.bounds.inset(by: insets).insetBy(dx: half, dy: half)
    }
}
#endif
