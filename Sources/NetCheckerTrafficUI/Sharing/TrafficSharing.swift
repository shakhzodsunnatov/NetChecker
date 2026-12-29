import SwiftUI
import NetCheckerTrafficCore

/// Копирует и отправляет запросы целиком: адрес, заголовки и тела запроса и ответа
@MainActor
enum TrafficSharing {
    enum Destination: CaseIterable {
        case copy
        case copyForTelegram
        case shareText
        case shareFile

        var title: String {
            switch self {
            case .copy: return "Copy Full API"
            case .copyForTelegram: return "Copy for Telegram"
            case .shareText: return "Share…"
            case .shareFile: return "Share as .txt File…"
            }
        }

        var systemImage: String {
            switch self {
            case .copy: return "doc.on.doc"
            case .copyForTelegram: return "paperplane"
            case .shareText: return "square.and.arrow.up"
            case .shareFile: return "doc.text"
            }
        }
    }

    static func send(_ records: [TrafficRecord], to destination: Destination) {
        guard !records.isEmpty else { return }
        let hidingSecrets = InspectorSettings.shared.hidesSecrets
        Task {
            // Тела бывают на мегабайты, поэтому текст собираем не на главном потоке
            let text = await Task.detached(priority: .userInitiated) {
                FullAPIFormatter.text(for: records, hidingSecrets: hidingSecrets)
            }.value
            switch destination {
            case .copy: copy(text, count: records.count)
            case .copyForTelegram: copyForTelegram(text)
            case .shareText: SystemSharing.present(text: text, title: FullAPIFormatter.title(for: records))
            case .shareFile: shareFile(text, records: records)
            }
        }
    }

    /// Скопировать произвольный текст
    static func copy(_ text: String, message: String) {
        SystemSharing.copy(text)
        ToastCenter.shared.show(message, systemImage: "checkmark")
    }

    // MARK: - Private

    private static func copy(_ text: String, count: Int) {
        copy(text, message: count == 1 ? "Full API copied" : "\(count) requests copied")
    }

    private static func copyForTelegram(_ text: String) {
        let message = TelegramMessage.codeBlock(text)
        let fits = message.utf16.count <= TelegramMessage.maxLength
        copy(message, message: fits ? "Copied for Telegram" : "Copied, too long for one message")
    }

    private static func shareFile(_ text: String, records: [TrafficRecord]) {
        do {
            let file = try SharedFile.write(text, name: FullAPIFormatter.fileName(for: records))
            SystemSharing.present(file: file)
        } catch {
            ToastCenter.shared.show("Couldn’t create the file", systemImage: "exclamationmark.triangle")
        }
    }
}

/// Временные файлы для отправки
enum SharedFile {
    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("NetChecker", isDirectory: true)

    /// Записать файл. Предыдущие файлы удаляются, чтобы запросы с токенами не копились на диске.
    static func write(_ text: String, name: String) throws -> URL {
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: file, options: .atomic)
        return file
    }
}
