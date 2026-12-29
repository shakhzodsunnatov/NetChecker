import Combine
import SwiftUI
import NetCheckerTrafficCore

/// Карточка запроса
struct RequestDetailScreen: View {
    private enum Tab: String, CaseIterable {
        case response = "Response"
        case request = "Request"
        case info = "Info"
    }

    @StateObject private var model: RecordModel
    @Binding private var path: [RequestRoute]
    @State private var tab = Tab.response
    @State private var sheet: RecordSheet?
    @State private var isMissing = false

    init(id: UUID, path: Binding<[RequestRoute]>) {
        _model = StateObject(wrappedValue: RecordModel(id: id))
        _path = path
    }

    var body: some View {
        Group {
            if let record = model.record {
                content(for: record)
            } else if isMissing {
                EmptyState("Request Deleted", systemImage: "trash", message: "It was cleared or replaced by newer requests.")
            } else {
                ProgressView()
            }
        }
        .task {
            // Запись только что отправленного запроса появляется чуть позже, чем открывается экран
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            isMissing = model.record == nil
        }
        .inlineTitle(model.record.map { $0.url.lastPathComponent.isEmpty ? $0.host : $0.url.lastPathComponent } ?? "Request")
        .toolbar {
            ToolbarItemGroup(placement: .inspectorTrailing) {
                if let record = model.record {
                    Button {
                        TrafficSharing.send([record], to: .copy)
                    } label: {
                        Label("Copy Full API", systemImage: "doc.on.doc")
                    }
                    Menu {
                        ShareActions(records: { [record] }, destinations: [.copyForTelegram, .shareText, .shareFile])
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    Menu {
                        RecordEditActions(record: { record }, sheet: $sheet)
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .recordSheet($sheet) { path.append(.record($0)) }
    }

    private func content(for record: TrafficRecord) -> some View {
        List {
            Section {
                RequestSummary(record: record)
            }
            Section {
                Picker("Section", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            switch tab {
            case .response: ResponseSections(record: record)
            case .request: RequestSections(record: record)
            case .info: InfoSections(record: record)
            }
        }
        .compactSections()
        .textSelection(.enabled)
    }
}

/// Одна запись. Обновляется, когда приходит ответ, и остаётся на экране, если её вытеснили новые запросы.
@MainActor
private final class RecordModel: ObservableObject {
    @Published private(set) var record: TrafficRecord?
    private var subscription: AnyCancellable?

    init(id: UUID) {
        let store = TrafficStore.shared
        record = store.record(for: id)
        // `$records` сообщает о значении до того, как оно записано, поэтому читаем на следующем шаге
        subscription = store.$records
            .receive(on: DispatchQueue.main)
            .compactMap { _ in store.record(for: id) }
            .removeDuplicates()
            .sink { [weak self] in self?.record = $0 }
    }
}

/// Что за запрос и чем он закончился
private struct RequestSummary: View {
    let record: TrafficRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Крупный текст или длинный статус не помещаются в одну строку
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    badges
                    Spacer()
                    metrics
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) { badges }
                    HStack(spacing: 8) { metrics }
                }
            }
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(.secondary)

            Text(record.url.absoluteString)
                .font(.footnote.monospaced())

            if let error = record.error {
                Text("\(error.localizedDescription)\n\(error.domain) \(error.code)")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            HStack(spacing: 10) {
                Text(record.timestamp, format: .dateTime.day().month().hour().minute().second())
                    .foregroundStyle(.secondary)
                SourceTags(record: record)
            }
            .font(.caption)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var badges: some View {
        Badge(record.method)
        if let response = record.response {
            Badge("\(response.statusCode) \(response.statusMessage)", tint: record.tint)
        } else {
            StatusBadge(record: record)
        }
    }

    @ViewBuilder
    private var metrics: some View {
        Text(record.formattedDuration)
        if record.responseSize > 0 {
            Text(BodySizeFormatter.format(bytes: record.responseSize))
        }
    }
}

private struct ResponseSections: View {
    let record: TrafficRecord

    var body: some View {
        if let response = record.response {
            BodySection(data: response.body, size: response.bodySize, contentType: response.contentType)
            HeadersSection(headers: response.headers)
        } else {
            Section {
                switch record.state {
                case .pending:
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Waiting for response").foregroundStyle(.secondary)
                    }
                case .cancelled:
                    Text("The app cancelled this request.").foregroundStyle(.secondary)
                case .failed, .completed:
                    Text("The request ended without a response.").foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct RequestSections: View {
    let record: TrafficRecord

    var body: some View {
        if !record.metadata.queryItems.isEmpty {
            Section("Query") {
                ForEach(Array(record.metadata.queryItems.enumerated()), id: \.offset) { _, item in
                    FieldRow(name: item.name, value: item.value ?? "")
                }
            }
        }
        BodySection(data: record.request.body, size: record.requestSize, contentType: record.request.contentType)
        HeadersSection(headers: record.request.headers)
    }
}
