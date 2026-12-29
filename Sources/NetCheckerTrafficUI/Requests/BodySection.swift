import SwiftUI
import NetCheckerTrafficCore

/// Тело запроса или ответа: начало прямо в карточке, целиком — на отдельном экране с поиском
struct BodySection: View {
    let data: Data?
    let size: Int64
    let contentType: ContentType?

    @State private var content: BodyContent?

    var body: some View {
        Section {
            switch content {
            case nil:
                if size > 0 { ProgressView() } else { note("No body") }
            case .empty:
                note("No body")
            case .notCaptured:
                note("Body not captured, it is larger than the limit set by the app")
            case .binary:
                note("Binary data can’t be shown as text")
            case .image(let image):
                image.resizable().scaledToFit().frame(maxHeight: 320).accessibilityLabel("Image from the response")
            case .text(let text):
                CodeText(text: text.preview, isJSON: text.isJSON)
                if text.isTruncated {
                    NavigationLink("Show All \(text.lineCount.formatted()) Lines") {
                        CodeText(text: text.full, isJSON: text.isJSON, isScrollable: true)
                            .ignoresSafeArea(edges: .bottom)
                            .inlineTitle("Body")
                    }
                }
            }
        } header: {
            HStack {
                Text("Body")
                Spacer()
                if size > 0 {
                    Text([contentType?.displayName, BodySizeFormatter.format(bytes: size)].compactMap { $0 }.joined(separator: " · "))
                        .textCase(nil)
                }
            }
        }
        .task(id: size) {
            let (data, size) = (data, size)
            content = await Task.detached(priority: .userInitiated) { BodyContent(data: data, size: size) }.value
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary)
    }
}

/// Тело, подготовленное к показу
enum BodyContent: Sendable {
    case empty
    case notCaptured
    case binary
    case image(Image)
    case text(BodyText)

    init(data: Data?, size: Int64) {
        guard let data, !data.isEmpty else {
            self = size > 0 ? .notCaptured : .empty
            return
        }
        if let json = JSONFormatter.format(data) {
            self = .text(BodyText(json, isJSON: true))
        } else if let text = String(data: data, encoding: .utf8) {
            self = .text(BodyText(text, isJSON: false))
        } else if let image = Self.image(from: data) {
            self = .image(image)
        } else {
            self = .binary
        }
    }

    private static func image(from data: Data) -> Image? {
        #if canImport(UIKit)
        UIImage(data: data)?.preparingForDisplay().map { Image(uiImage: $0) }
        #else
        NSImage(data: data).map { Image(nsImage: $0) }
        #endif
    }
}

/// Текст тела и его начало, которое быстро показывается в карточке
struct BodyText: Sendable {
    private static let previewLines = 120
    private static let previewLength = 12_000

    let full: String
    let preview: String
    let isJSON: Bool
    let lineCount: Int

    var isTruncated: Bool { preview.utf8.count < full.utf8.count }

    init(_ text: String, isJSON: Bool) {
        full = text
        self.isJSON = isJSON

        var lines = 1
        var end: String.Index?
        let bytes = text.utf8
        for (offset, index) in zip(0..., bytes.indices) {
            if bytes[index] == UInt8(ascii: "\n") {
                if lines == Self.previewLines, end == nil { end = index }
                lines += 1
            }
            // Файл в одну строку тоже нужно обрезать, но не посередине символа
            if offset >= Self.previewLength, end == nil { end = String.Index(index, within: text) }
        }
        lineCount = lines
        preview = end.map { String(text[..<$0]) } ?? text
    }
}
