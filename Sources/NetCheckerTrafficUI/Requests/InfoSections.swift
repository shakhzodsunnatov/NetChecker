import SwiftUI
import NetCheckerTrafficCore

/// Тайминги, соединение, редиректы и источник записи
struct InfoSections: View {
    let record: TrafficRecord

    var body: some View {
        if let timings = record.timings {
            Section("Timing") {
                ForEach(TimingPhase.phases(of: timings)) { TimingRow(phase: $0, total: timings.total) }
                LabeledContent("First Byte", value: DurationFormatter.format(timings.timeToFirstByte))
                LabeledContent("Total", value: DurationFormatter.format(record.duration))
            }
            .monospacedDigit()
            connection(timings)
        } else {
            Section("Timing") {
                Text(record.isMocked ? "Mocked responses never reach the network." : "No network timings for this request.")
                    .foregroundStyle(.secondary)
            }
        }
        if !record.redirects.isEmpty {
            Section("Redirects") {
                ForEach(Array(record.redirects.enumerated()), id: \.offset) { _, hop in
                    FieldRow(name: "\(hop.statusCode) → \(hop.toURL.host ?? "")", value: hop.toURL.absoluteString)
                }
            }
        }
        if let source = record.metadata.mcpSource {
            Section("AI Tool") {
                LabeledContent("Name", value: [source.toolName, source.toolVersion].compactMap { $0 }.joined(separator: " "))
                if !record.metadata.tags.isEmpty {
                    LabeledContent("Tags", value: record.metadata.tags.joined(separator: ", "))
                }
            }
        }
    }

    private func connection(_ timings: RequestTimings) -> some View {
        Section("Connection") {
            if let name = timings.protocolName { LabeledContent("Protocol", value: name) }
            if let version = timings.tlsVersion { LabeledContent("Security", value: version) }
            if let address = timings.remoteAddress { LabeledContent("Address", value: address) }
            LabeledContent("Connection", value: timings.connectionReused ? "Reused" : "New")
            if timings.proxyConnection { LabeledContent("Proxy", value: "Yes") }
            if record.response?.isFromCache == true { LabeledContent("Cache", value: "Yes") }
            LabeledContent("Timeout", value: DurationFormatter.format(record.request.timeoutInterval))
        }
    }
}

/// Этап запроса на шкале времени
private struct TimingPhase: Identifiable {
    var id: String { name }
    let name: String
    let tint: Color
    let start: TimeInterval
    let duration: TimeInterval

    /// Этапы по порядку. Пропущенные (соединение уже было открыто) не показываются.
    static func phases(of timings: RequestTimings) -> [TimingPhase] {
        var start: TimeInterval = 0
        let all: [(String, Color, TimeInterval)] = [
            ("DNS", .blue, timings.dnsLookup),
            ("Connect", .orange, timings.tcpConnect),
            ("TLS", .purple, timings.tlsHandshake ?? 0),
            ("Send", .green, timings.requestSend),
            ("Wait", .cyan, timings.serverWait),
            ("Download", .indigo, timings.responseReceive)
        ]
        return all.compactMap { name, tint, duration in
            guard duration > 0 else { return nil }
            defer { start += duration }
            return TimingPhase(name: name, tint: tint, start: start, duration: duration)
        }
    }
}

private struct TimingRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric private var nameWidth = 78.0

    let phase: TimingPhase
    let total: TimeInterval

    var body: some View {
        // При крупном тексте шкале не остаётся места
        if typeSize.isAccessibilitySize {
            LabeledContent(phase.name, value: DurationFormatter.format(phase.duration))
        } else {
            timeline
        }
    }

    private var timeline: some View {
        HStack(spacing: 12) {
            Text(phase.name).frame(width: nameWidth, alignment: .leading)
            GeometryReader { proxy in
                let scale = total > 0 ? proxy.size.width / total : 0
                Capsule()
                    .fill(phase.tint)
                    .frame(width: max(3, min(phase.duration * scale, proxy.size.width)), height: 8)
                    .offset(x: min(phase.start * scale, proxy.size.width - 3))
                    .frame(maxHeight: .infinity)
            }
            Text(DurationFormatter.format(phase.duration))
                .foregroundStyle(.secondary)
                .frame(minWidth: 58, alignment: .trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
