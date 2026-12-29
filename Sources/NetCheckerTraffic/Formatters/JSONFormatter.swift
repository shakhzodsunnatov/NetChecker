import Foundation

/// Форматирование JSON.
///
/// Работает с текстом, а не с распарсенными объектами: порядок ключей и запись чисел остаются такими,
/// какими их прислал сервер.
public enum JSONFormatter {
    /// Отформатировать JSON с отступами.
    /// - Parameter hiding: поля, значения которых заменяются на `***` (сравнение без учёта регистра).
    /// - Returns: `nil`, если это не JSON.
    public static func format(_ data: Data, hiding fields: Set<String> = []) -> String? {
        guard isValid(data) else { return nil }
        var printer = JSONPrettyPrinter(bytes: [UInt8](data), hiddenFields: fields)
        return printer.print()
    }

    /// Отформатировать JSON из строки
    public static func format(_ string: String, hiding fields: Set<String> = []) -> String? {
        format(Data(string.utf8), hiding: fields)
    }

    /// Является ли строка валидным JSON
    public static func isValid(_ string: String) -> Bool {
        isValid(Data(string.utf8))
    }

    /// Являются ли данные валидным JSON
    public static func isValid(_ data: Data) -> Bool {
        (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) != nil
    }

    /// Поля, которые обычно содержат секреты
    public static let sensitiveFields: Set<String> = [
        "password", "passwd", "pass", "token", "access_token", "accesstoken", "refresh_token", "refreshtoken",
        "id_token", "secret", "client_secret", "api_key", "apikey", "ssn", "social_security", "credit_card",
        "card_number", "cardnumber", "pan", "cvv", "cvc", "pin", "pin_code", "otp"
    ]
}

/// Расставляет отступы в уже проверенном JSON.
private struct JSONPrettyPrinter {
    let bytes: [UInt8]
    let hiddenFields: Set<String>

    private var position = 0
    private var output: [UInt8] = []

    init(bytes: [UInt8], hiddenFields: Set<String>) {
        self.bytes = bytes
        self.hiddenFields = Set(hiddenFields.map { $0.lowercased() })
        output.reserveCapacity(bytes.count * 2)
    }

    mutating func print() -> String {
        // BOM в начале файла допустим для парсера, но в тексте не нужен
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { position = 3 }
        writeValue(depth: 0)
        return String(decoding: output, as: UTF8.self)
    }

    private mutating func writeValue(depth: Int) {
        skipSpaces()
        guard position < bytes.count else { return }
        switch bytes[position] {
        case UInt8(ascii: "{"):
            writeContainer(closing: UInt8(ascii: "}"), depth: depth, isObject: true)
        case UInt8(ascii: "["):
            writeContainer(closing: UInt8(ascii: "]"), depth: depth, isObject: false)
        case UInt8(ascii: "\""):
            output.append(contentsOf: readString())
        default:
            while position < bytes.count, !Self.isDelimiter(bytes[position]) {
                output.append(bytes[position])
                position += 1
            }
        }
    }

    private mutating func writeContainer(closing: UInt8, depth: Int, isObject: Bool) {
        output.append(bytes[position])
        position += 1
        skipSpaces()
        guard position < bytes.count, bytes[position] != closing else {
            output.append(closing)
            position += 1
            return
        }

        while position < bytes.count {
            writeNewLine(depth: depth + 1)
            if isObject {
                skipSpaces()
                let key = readString()
                output.append(contentsOf: key)
                output.append(contentsOf: Array(": ".utf8))
                skipSpaces()
                position += 1 // двоеточие
                if isHidden(key) {
                    let start = output.count
                    writeValue(depth: depth + 1)
                    output.removeSubrange(start...)
                    output.append(contentsOf: Array("\"***\"".utf8))
                } else {
                    writeValue(depth: depth + 1)
                }
            } else {
                writeValue(depth: depth + 1)
            }

            skipSpaces()
            guard position < bytes.count, bytes[position] == UInt8(ascii: ",") else { break }
            output.append(UInt8(ascii: ","))
            position += 1
        }

        writeNewLine(depth: depth)
        output.append(closing)
        position += 1
    }

    private func isHidden(_ key: [UInt8]) -> Bool {
        guard !hiddenFields.isEmpty else { return false }
        return hiddenFields.contains(String(decoding: key.dropFirst().dropLast(), as: UTF8.self).lowercased())
    }

    /// Читает строку вместе с кавычками; `\/` и `\uXXXX` превращает в обычные символы, чтобы текст читался.
    private mutating func readString() -> [UInt8] {
        var result: [UInt8] = [UInt8(ascii: "\"")]
        position += 1
        while position < bytes.count {
            let byte = bytes[position]
            if byte == UInt8(ascii: "\"") {
                position += 1
                break
            }
            guard byte == UInt8(ascii: "\\"), position + 1 < bytes.count else {
                result.append(byte)
                position += 1
                continue
            }
            switch bytes[position + 1] {
            case UInt8(ascii: "/"):
                result.append(UInt8(ascii: "/"))
                position += 2
            case UInt8(ascii: "u"):
                if let (scalar, length) = unicodeEscape(at: position) {
                    result.append(contentsOf: Array(String(Character(scalar)).utf8))
                    position += length
                } else {
                    result.append(contentsOf: [byte, bytes[position + 1]])
                    position += 2
                }
            default:
                result.append(contentsOf: [byte, bytes[position + 1]])
                position += 2
            }
        }
        result.append(UInt8(ascii: "\""))
        return result
    }

    /// Символ из `\uXXXX` (или суррогатной пары) и длина записи. `nil`, если его нельзя показать без экранирования.
    private func unicodeEscape(at start: Int) -> (Unicode.Scalar, Int)? {
        guard let high = hexUnit(at: start) else { return nil }
        if UTF16.isLeadSurrogate(high) {
            guard let low = hexUnit(at: start + 6), UTF16.isTrailSurrogate(low) else { return nil }
            let value = 0x10000 + (UInt32(high) - 0xD800) << 10 + (UInt32(low) - 0xDC00)
            return Unicode.Scalar(value).map { ($0, 12) }
        }
        guard high >= 0x20, high != 0x22, high != 0x5C, !(0x7F...0x9F).contains(high),
              let scalar = Unicode.Scalar(UInt32(high)) else { return nil }
        return (scalar, 6)
    }

    private func hexUnit(at start: Int) -> UInt16? {
        guard start + 6 <= bytes.count, bytes[start] == UInt8(ascii: "\\"), bytes[start + 1] == UInt8(ascii: "u") else {
            return nil
        }
        return UInt16(String(decoding: bytes[(start + 2)..<(start + 6)], as: UTF8.self), radix: 16)
    }

    private mutating func writeNewLine(depth: Int) {
        output.append(UInt8(ascii: "\n"))
        output.append(contentsOf: repeatElement(UInt8(ascii: " "), count: depth * 2))
    }

    private mutating func skipSpaces() {
        while position < bytes.count, Self.isSpace(bytes[position]) { position += 1 }
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09
    }

    private static func isDelimiter(_ byte: UInt8) -> Bool {
        isSpace(byte) || byte == UInt8(ascii: ",") || byte == UInt8(ascii: "}") || byte == UInt8(ascii: "]")
    }
}
