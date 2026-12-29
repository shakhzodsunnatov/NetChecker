import Foundation

/// Сообщение для Telegram: текст внутри ``` ```, который приложение при отправке само превращает в блок кода.
public enum TelegramMessage {
    /// Более длинный текст Telegram делит на несколько сообщений
    public static let maxLength = 4096

    /// Текст в ограждении ```. Такие же кавычки внутри текста разрываются невидимым символом, иначе блок
    /// закончится на них.
    public static func codeBlock(_ text: String) -> String {
        let safe = text.trimmingCharacters(in: .newlines).replacingOccurrences(of: "```", with: "``\u{200B}`")
        return "```\n\(safe)\n```"
    }
}
