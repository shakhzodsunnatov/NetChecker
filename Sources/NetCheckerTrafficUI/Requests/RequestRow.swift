import SwiftUI
import NetCheckerTrafficCore

/// Строка списка запросов
struct RequestRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    let record: TrafficRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Badge(record.method)
                Text(record.path)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                StatusBadge(record: record)
            }
            // Крупный текст не помещается в одну строку
            let isStacked = typeSize.isAccessibilitySize
            let layout = isStacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text(record.timestamp, format: .dateTime.hour().minute().second())
                    .fixedSize()
                Text(record.host)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !isStacked { Spacer(minLength: 4) }
                if record.state != .pending {
                    Text(outcome).fixedSize(horizontal: !isStacked, vertical: true)
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)

            if SourceTags.isNeeded(for: record) {
                SourceTags(record: record)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var outcome: String {
        guard record.responseSize > 0 else { return record.formattedDuration }
        return "\(record.formattedDuration) · \(BodySizeFormatter.format(bytes: record.responseSize))"
    }
}
