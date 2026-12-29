import Foundation

/// Тип содержимого тела
public enum ContentType: Codable, Sendable, Hashable {
    case json
    case xml
    case html
    case plainText
    case formUrlEncoded
    case multipartFormData
    case image
    case pdf
    case binary
    case other(String)

    /// Создать из MIME-типа, в том числе с параметрами: `application/json; charset=utf-8`
    public init(mimeType: String?) {
        guard let mimeType = mimeType?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased(),
              !mimeType.isEmpty else {
            self = .binary
            return
        }
        switch mimeType {
        case _ where mimeType.hasPrefix("image/"): self = .image
        case _ where mimeType.hasSuffix("/json") || mimeType.hasSuffix("+json"): self = .json
        case _ where mimeType.hasSuffix("/xml") || mimeType.hasSuffix("+xml"): self = .xml
        case "text/html": self = .html
        case "text/plain": self = .plainText
        case "application/x-www-form-urlencoded": self = .formUrlEncoded
        case "multipart/form-data": self = .multipartFormData
        case "application/pdf": self = .pdf
        case "application/octet-stream": self = .binary
        default: self = .other(mimeType)
        }
    }

    /// Создать из заголовков
    public init(headers: [String: String]) {
        self.init(mimeType: headers.first { $0.key.caseInsensitiveCompare("Content-Type") == .orderedSame }?.value)
    }

    /// Название для отображения
    public var displayName: String {
        switch self {
        case .json: return "JSON"
        case .xml: return "XML"
        case .html: return "HTML"
        case .plainText: return "Text"
        case .formUrlEncoded: return "Form"
        case .multipartFormData: return "Multipart"
        case .image: return "Image"
        case .pdf: return "PDF"
        case .binary: return "Binary"
        case .other(let mimeType): return mimeType
        }
    }
}
