import SwiftUI
import NetCheckerTrafficCore

/// Короткая цветная метка: метод, статус
struct Badge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold).monospaced())
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
            .fixedSize()
    }

    init(_ text: String, tint: Color) {
        self.text = text
        self.tint = tint
    }

    init(_ method: HTTPMethod) {
        self.init(method.rawValue, tint: method.tint)
    }
}

/// Статус запроса: код ответа, ошибка или ожидание
struct StatusBadge: View {
    let record: TrafficRecord

    var body: some View {
        if let code = record.statusCode {
            Badge(String(code), tint: record.tint)
        } else if record.state == .pending {
            ProgressView().controlSize(.small).accessibilityLabel("Waiting for response")
        } else {
            Badge(record.error?.category.displayName ?? record.state.displayName, tint: record.tint)
        }
    }
}

/// Откуда взялся ответ: мок, другой сервер, AI-инструмент
struct SourceTags: View {
    let record: TrafficRecord

    var body: some View {
        HStack(spacing: 10) {
            if let name = record.metadata.mockName {
                tag(name, systemImage: "theatermasks", tint: .purple).accessibilityLabel("Mock: \(name)")
            }
            if let name = record.metadata.environmentName {
                tag(name, systemImage: "server.rack", tint: .teal).accessibilityLabel("Server: \(name)")
            }
            if let source = record.metadata.mcpSource {
                tag(source.toolName, systemImage: "cpu", tint: .indigo).accessibilityLabel("From \(source.toolName)")
            }
        }
    }

    private func tag(_ text: String, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .labelStyle(.compact)
            .font(.caption)
            .foregroundStyle(tint)
            .lineLimit(1)
    }

    static func isNeeded(for record: TrafficRecord) -> Bool {
        let metadata = record.metadata
        return metadata.mockName != nil || metadata.environmentName != nil || metadata.mcpSource != nil
    }
}

/// Значок вплотную к тексту
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

extension LabelStyle where Self == CompactLabelStyle {
    static var compact: CompactLabelStyle { CompactLabelStyle() }
}
