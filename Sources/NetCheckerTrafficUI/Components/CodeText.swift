import SwiftUI

/// Текст, который можно выделять по частям. На iOS с подсветкой JSON и поиском.
struct CodeText: View {
    let text: String
    var isJSON = false

    /// `true` — занимает весь экран и прокручивается сам, `false` — растёт по высоте текста
    var isScrollable = false

    var body: some View {
        #if canImport(UIKit)
        CodeTextView(text: text, isJSON: isJSON, isScrollable: isScrollable)
        #else
        if isScrollable {
            ScrollView { label.padding() }
        } else {
            label
        }
        #endif
    }

    #if !canImport(UIKit)
    private var label: some View {
        Text(text)
            .font(.callout.monospaced())
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif
}

#if canImport(UIKit)
private struct CodeTextView: UIViewRepresentable {
    let text: String
    let isJSON: Bool
    let isScrollable: Bool

    final class Coordinator {
        var shownText: String?
        var highlighting: Task<Void, Never>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isScrollEnabled = isScrollable
        view.isFindInteractionEnabled = isScrollable
        view.backgroundColor = .clear
        view.font = .code
        view.adjustsFontForContentSizeCategory = true
        view.textContainer.lineFragmentPadding = 0
        view.textContainerInset = isScrollable ? UIEdgeInsets(top: 12, left: 16, bottom: 24, right: 16) : .zero
        view.alwaysBounceVertical = isScrollable
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.shownText != text else { return }
        coordinator.shownText = text
        coordinator.highlighting?.cancel()
        view.text = text
        guard isJSON else { return }

        // Сначала показываем текст, потом раскрашиваем: разбор большого ответа не должен задерживать экран
        coordinator.highlighting = Task {
            let text = text
            let spans = await Task.detached(priority: .userInitiated) { JSONHighlighter.spans(in: text) }.value
            guard !Task.isCancelled, let storage = view.textStorage as NSTextStorage? else { return }
            storage.beginEditing()
            for span in spans { storage.addAttribute(.foregroundColor, value: span.kind.color, range: span.range) }
            storage.endEditing()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard !isScrollable, let width = proposal.width, width.isFinite else { return nil }
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }
}

extension UIFont {
    /// Моноширинный шрифт, который следует системному размеру текста
    static var code: UIFont {
        UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: 13, weight: .regular))
    }
}

private extension JSONHighlighter.Kind {
    var color: UIColor {
        switch self {
        case .key: return .systemBlue
        case .string: return .systemOrange
        case .number: return .systemTeal
        case .literal: return .systemPurple
        }
    }
}
#endif
