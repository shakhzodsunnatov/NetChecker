import XCTest
@testable import NetCheckerTrafficCore

@MainActor
final class TrafficTests: XCTestCase {
    // MARK: - Модели

    func testStatusCategoryClassification() {
        XCTAssertEqual(StatusCategory(statusCode: 200), .success)
        XCTAssertEqual(StatusCategory(statusCode: 301), .redirect)
        XCTAssertEqual(StatusCategory(statusCode: 404), .clientError)
        XCTAssertEqual(StatusCategory(statusCode: 500), .serverError)
    }

    func testContentTypeDetection() {
        XCTAssertEqual(ContentType(mimeType: "application/json"), .json)
        XCTAssertEqual(ContentType(mimeType: "text/html"), .html)
        XCTAssertEqual(ContentType(mimeType: "text/plain"), .plainText)
    }

    func testCancelledRequestIsNotAnError() {
        var record = makeRecord("/a")
        record.fail(with: URLError(.cancelled))
        XCTAssertEqual(record.state, .cancelled)
        XCTAssertFalse(record.isError)
    }

    // MARK: - Хранилище

    func testStoreUpdatesTheRightRecordAfterEviction() {
        let store = TrafficStore(maxRecords: 3)
        let records = (0..<5).map { makeRecord("/\($0)") }
        records.forEach(store.add)

        store.update(id: records[3].id) { $0.complete(with: ResponseData(statusCode: 200)) }
        store.update(id: records[0].id) { $0.complete(with: ResponseData(statusCode: 500)) }

        XCTAssertEqual(store.records.map(\.path), ["/2", "/3", "/4"])
        XCTAssertEqual(store.records.map(\.statusCode), [nil, 200, nil])
        XCTAssertNil(store.record(for: records[0].id))
    }

    func testStoreFindsRecordsAfterRemoval() {
        let store = TrafficStore(maxRecords: 3)
        let records = (0..<5).map { makeRecord("/\($0)") }
        records.forEach(store.add)

        store.remove(ids: [records[3].id])
        let new = makeRecord("/new")
        store.add(new)

        XCTAssertEqual(store.record(for: records[4].id)?.path, "/4")
        XCTAssertEqual(store.record(for: new.id)?.path, "/new")
        store.maxRecords = 1
        XCTAssertEqual(store.records.map(\.path), ["/new"])
    }

    func testStoreIgnoresNewRecordsWhenPaused() {
        let store = TrafficStore()
        store.isRecordingEnabled = false
        store.add(makeRecord("/a"))
        XCTAssertEqual(store.count, 0)
    }

    // MARK: - Фильтр

    func testFilterCombinesConditions() {
        let ok = makeRecord("/users", status: 200)
        let notFound = makeRecord("/users/7", status: 404)
        let post = makeRecord("/login", method: .post, status: 500, body: #"{"message":"Нет доступа"}"#)

        var filter = TrafficFilter()
        XCTAssertEqual(filter.apply(to: [ok, notFound, post]).count, 3)
        filter.onlyErrors = true
        XCTAssertEqual(filter.apply(to: [ok, notFound, post]).map(\.path), ["/users/7", "/login"])
        filter.methods = [.post]
        XCTAssertEqual(filter.apply(to: [ok, notFound, post]).map(\.path), ["/login"])
        filter = TrafficFilter()
        filter.searchText = " НЕТ ДОСТУПА "
        XCTAssertEqual(filter.apply(to: [ok, notFound, post]).map(\.path), ["/login"])
        filter.searchText = "404"
        XCTAssertEqual(filter.apply(to: [ok, notFound, post]).map(\.path), ["/users/7"])
    }

    // MARK: - Сводка

    func testStatistics() {
        let records = (1...20).map { makeRecord("/\($0)", status: $0 == 20 ? 500 : 200, duration: Double($0)) }
            + [makeRecord("/pending")]
        let statistics = TrafficStatistics(from: records)

        XCTAssertEqual(statistics.totalRequests, 21)
        XCTAssertEqual(statistics.failedRequests, 1)
        XCTAssertEqual(statistics.pendingRequests, 1)
        XCTAssertEqual(statistics.successRate, 0.95, accuracy: 0.001)
        XCTAssertEqual(statistics.medianDuration, 10)
        XCTAssertEqual(statistics.p95Duration, 19)
        XCTAssertEqual(statistics.slowest.first?.path, "/20")
        XCTAssertEqual(statistics.hosts.first?.requests, 21)
    }

    // MARK: - Helpers

    private func makeRecord(
        _ path: String, method: HTTPMethod = .get, status: Int? = nil, body: String? = nil, duration: TimeInterval = 0.1
    ) -> TrafficRecord {
        var record = TrafficRecord(request: RequestData(url: URL(string: "https://api.test.com\(path)")!, method: method))
        if let status {
            record.complete(
                with: ResponseData(statusCode: status, body: body.map { Data($0.utf8) }),
                at: record.timestamp.addingTimeInterval(duration)
            )
            record.duration = duration
        }
        return record
    }
}
