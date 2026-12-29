import SwiftUI
import NetCheckerTrafficCore

/// Сводка по запросам, которые сейчас видны в списке
struct StatisticsScreen: View {
    let isFiltered: Bool
    @Binding private var path: [RequestRoute]

    /// Сводка считается один раз при открытии: цифры не должны меняться, пока их читают
    @State private var statistics: TrafficStatistics

    init(records: [TrafficRecord], isFiltered: Bool, path: Binding<[RequestRoute]>) {
        _statistics = State(initialValue: TrafficStatistics(from: records))
        self.isFiltered = isFiltered
        _path = path
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Requests", value: statistics.totalRequests.formatted())
                LabeledContent("Successful", value: statistics.successRate.formatted(.percent.precision(.fractionLength(0))))
                LabeledContent("Errors", value: statistics.failedRequests.formatted())
                if statistics.pendingRequests > 0 {
                    LabeledContent("Waiting", value: statistics.pendingRequests.formatted())
                }
            } footer: {
                if isFiltered { Text("Only requests that match the current filter are counted.") }
            }
            Section("Response Time") {
                LabeledContent("Median", value: DurationFormatter.format(statistics.medianDuration))
                LabeledContent("Average", value: DurationFormatter.format(statistics.averageDuration))
                LabeledContent("95th Percentile", value: DurationFormatter.format(statistics.p95Duration))
            }
            Section("Traffic") {
                LabeledContent("Received", value: BodySizeFormatter.format(bytes: statistics.bytesReceived))
                LabeledContent("Sent", value: BodySizeFormatter.format(bytes: statistics.bytesSent))
            }
            if !statistics.statusCategories.isEmpty {
                Section("Status Codes") {
                    ForEach(StatusCategory.allCases.filter { statistics.statusCategories[$0] != nil }, id: \.self) { category in
                        LabeledContent {
                            Text(statistics.statusCategories[category] ?? 0, format: .number)
                        } label: {
                            Badge(category.shortName, tint: category.tint)
                        }
                    }
                }
            }
            if !statistics.hosts.isEmpty {
                Section("Hosts") {
                    ForEach(statistics.hosts) { host in
                        LabeledContent {
                            Text(host.requests, format: .number)
                        } label: {
                            Text(host.host)
                            if host.errors > 0 {
                                Text("^[\(host.errors) error](inflect: true)").foregroundStyle(.red)
                            }
                        }
                    }
                }
            }
            if !statistics.slowest.isEmpty {
                Section("Slowest") {
                    ForEach(statistics.slowest) { record in
                        Button {
                            path.append(.record(record.id))
                        } label: {
                            RequestRow(record: record)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .monospacedDigit()
        .inlineTitle(isFiltered ? "Statistics (Filtered)" : "Statistics")
    }
}
