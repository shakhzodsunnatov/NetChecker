import Foundation
#if canImport(UIKit)
import LinkPresentation
import UIKit
#else
import AppKit
#endif

/// Буфер обмена и системное меню «Поделиться»
@MainActor
enum SystemSharing {
    #if canImport(UIKit)
    static func copy(_ text: String) {
        UIPasteboard.general.string = text
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func present(text: String, title: String) {
        present([TextItem(text: text, title: title)])
    }

    static func present(file: URL) {
        present([file])
    }

    /// Меню открывается напрямую, а не через `.sheet`: так оно не может появиться раньше своего содержимого
    /// и показать пустой экран.
    private static func present(_ items: [Any]) {
        guard let top = UIApplication.shared.topViewController else { return }
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        top.present(controller, animated: true)
    }

    /// Текст с понятным заголовком в меню и темой письма
    private final class TextItem: NSObject, UIActivityItemSource {
        private let text: String
        private let title: String

        init(text: String, title: String) {
            self.text = text
            self.title = title
        }

        func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { text }

        func activityViewController(
            _ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?
        ) -> Any? { text }

        func activityViewController(
            _ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?
        ) -> String { title }

        func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
            let metadata = LPLinkMetadata()
            metadata.title = title
            return metadata
        }
    }
    #else
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func present(text: String, title: String) {
        present([text])
    }

    static func present(file: URL) {
        present([file])
    }

    private static func present(_ items: [Any]) {
        guard let view = NSApp.keyWindow?.contentView else { return }
        let point = NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        NSSharingServicePicker(items: items).show(relativeTo: point, of: view, preferredEdge: .minY)
    }
    #endif
}
