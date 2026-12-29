#if canImport(UIKit)
import UIKit

/// Вид кнопки: круглый полупрозрачный фон, значок и счётчик новых ошибок
final class FloatingButtonViewController: UIViewController {
    private static let diameter: CGFloat = 48

    let button = UIButton(type: .system)
    private let badge = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let background = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        background.isUserInteractionEnabled = false
        background.clipsToBounds = true
        background.layer.cornerRadius = Self.diameter / 2
        background.layer.borderWidth = 1 / max(traitCollection.displayScale, 1)
        background.layer.borderColor = UIColor.separator.cgColor

        // Фон задан через конфигурацию: добавленный вручную, он закрывал бы собой значок
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "network")
        configuration.preferredSymbolConfigurationForImage = .init(pointSize: 19, weight: .medium)
        configuration.baseForegroundColor = .label
        configuration.background.customView = background
        configuration.background.cornerRadius = Self.diameter / 2
        button.configuration = configuration
        button.accessibilityLabel = "Open NetChecker"
        button.accessibilityIdentifier = "netchecker.floatingButton"
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.18
        button.layer.shadowRadius = 6
        button.layer.shadowOffset = CGSize(width: 0, height: 2)

        badge.font = .systemFont(ofSize: 11, weight: .bold)
        badge.textColor = .white
        badge.textAlignment = .center
        badge.backgroundColor = .systemRed
        badge.clipsToBounds = true
        badge.layer.cornerRadius = 9
        badge.isHidden = true

        for subview in [button, badge] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: Self.diameter),
            button.heightAnchor.constraint(equalToConstant: Self.diameter),
            button.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            badge.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: 4),
            badge.topAnchor.constraint(equalTo: button.topAnchor, constant: -4),
            badge.heightAnchor.constraint(equalToConstant: 18),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 18)
        ])
    }

    func show(errorCount: Int) {
        loadViewIfNeeded()
        badge.isHidden = errorCount == 0
        badge.text = errorCount > 99 ? " 99+ " : errorCount > 9 ? " \(errorCount) " : "\(errorCount)"
        button.accessibilityValue = errorCount == 0 ? nil : "\(errorCount) new errors"
    }
}
#endif
