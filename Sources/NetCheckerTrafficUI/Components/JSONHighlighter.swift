import Foundation

/// Находит в JSON ключи, строки, числа и `true/false/null` для подсветки
enum JSONHighlighter {
    enum Kind: Sendable, Equatable {
        case key
        case string
        case number
        case literal
    }

    struct Span: Sendable, Equatable {
        let range: NSRange
        let kind: Kind
    }

    /// Более длинный текст не раскрашивается: сотни тысяч атрибутов тормозят прокрутку сильнее, чем помогают
    static let maxLength = 300_000

    static func spans(in text: String) -> [Span] {
        let units = Array(text.utf16)
        guard units.count <= maxLength else { return [] }

        var spans: [Span] = []
        var index = 0
        while index < units.count {
            let start = index
            switch units[index] {
            case UInt16(ascii: "\""):
                index = endOfString(in: units, from: index)
                let kind: Kind = nextIsColon(in: units, from: index) ? .key : .string
                spans.append(Span(range: NSRange(location: start, length: index - start), kind: kind))
            case UInt16(ascii: "-"), UInt16(ascii: "0")...UInt16(ascii: "9"):
                while index < units.count, isPartOfNumber(units[index]) { index += 1 }
                spans.append(Span(range: NSRange(location: start, length: index - start), kind: .number))
            case UInt16(ascii: "a")...UInt16(ascii: "z"):
                while index < units.count, (UInt16(ascii: "a")...UInt16(ascii: "z")).contains(units[index]) { index += 1 }
                spans.append(Span(range: NSRange(location: start, length: index - start), kind: .literal))
            default:
                index += 1
            }
        }
        return spans
    }

    private static func endOfString(in units: [UInt16], from start: Int) -> Int {
        var index = start + 1
        while index < units.count {
            if units[index] == UInt16(ascii: "\\") {
                index += 2
            } else if units[index] == UInt16(ascii: "\"") {
                return index + 1
            } else {
                index += 1
            }
        }
        return units.count
    }

    private static func nextIsColon(in units: [UInt16], from start: Int) -> Bool {
        var index = start
        while index < units.count, units[index] == 32 || units[index] == 10 || units[index] == 13 || units[index] == 9 {
            index += 1
        }
        return index < units.count && units[index] == UInt16(ascii: ":")
    }

    private static func isPartOfNumber(_ unit: UInt16) -> Bool {
        switch unit {
        case UInt16(ascii: "0")...UInt16(ascii: "9"), UInt16(ascii: "-"), UInt16(ascii: "+"),
             UInt16(ascii: "."), UInt16(ascii: "e"), UInt16(ascii: "E"):
            return true
        default:
            return false
        }
    }
}

private extension UInt16 {
    init(ascii: Unicode.Scalar) {
        self.init(UInt8(ascii: ascii))
    }
}
