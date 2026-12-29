import XCTest
@testable import NetCheckerTraffic
@testable import NetCheckerTrafficCore

/// Логика экранов инспектора, которую можно проверить без интерфейса
final class InspectorLogicTests: XCTestCase {
    private func record(
        _ url: String = "https://api.example.com/v1/login?a=1",
        method: String = "POST",
        headers: [String: String] = ["Content-Type": "application/json", "Content-Length": "13"],
        body: Data? = Data(#"{"b":"x + y"}"#.utf8)
    ) throws -> TrafficRecord {
        var request = URLRequest(url: try XCTUnwrap(URL(string: url)))
        request.httpMethod = method
        request.allHTTPHeaderFields = headers
        request.httpBody = body
        return TrafficRecord(request: RequestData(from: request))
    }

    // MARK: - Повтор запроса

    func testDraftKeepsRequestAndDropsOldLength() throws {
        let request = try RequestDraft(record: record()).request()

        XCTAssertEqual(request.url?.absoluteString, "https://api.example.com/v1/login?a=1")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertNil(request.value(forHTTPHeaderField: "Content-Length"))
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String]
        XCTAssertEqual(body, ["b": "x + y"])
    }

    func testDraftKeepsBinaryBodyUntilItIsReplaced() throws {
        let binary = Data([0xFF, 0xD8, 0xFF, 0x00])
        var draft = try RequestDraft(record: record(body: binary))
        XCTAssertEqual(try draft.request().httpBody, binary)

        draft.removeBinaryBody()
        XCTAssertNil(try draft.request().httpBody)
    }

    func testDraftRejectsAddressWithoutServer() throws {
        var draft = try RequestDraft(record: record())
        for address in ["", "api.example.com/v1", "ftp://example.com", "https://"] {
            draft.url = address
            XCTAssertThrowsError(try draft.request(), address)
        }
    }

    func testHeadersSkipEmptyNames() {
        let fields = [HeaderField(name: " A ", value: " 1 "), HeaderField(name: "", value: "2")]
        XCTAssertEqual(HeaderField.headers(from: fields), ["A": "1"])
    }

    // MARK: - Моки

    func testMockFromRecordMatchesSamePathOnAnyServer() throws {
        let rule = MockDraft(record: try record()).rule

        XCTAssertEqual(rule.matching.path, "/v1/login")
        XCTAssertEqual(rule.matching.method, .post)
        XCTAssertNil(rule.matching.urlPattern)
        XCTAssertNil(rule.matching.host)
        XCTAssertNil(rule.limits)
    }

    func testEditingKeepsWhatTheFormDoesNotShow() {
        let expiry = Date(timeIntervalSinceNow: 600)
        let binary = Data([0xFF, 0x00, 0xFE])
        let original = MockRule(
            name: "Photo", isEnabled: false, priority: 7,
            matching: MockMatching(urlPattern: "*/photo*", method: .get, headers: ["X-Scene": "1"]),
            action: .respond(MockResponse(statusCode: 201, headers: ["A": "b"], body: binary, delay: 2)),
            limits: MockLimits(maxActivations: 3, expiresAt: expiry)
        )

        let saved = MockDraft(rule: original).rule

        XCTAssertEqual(saved.id, original.id)
        XCTAssertFalse(saved.isEnabled)
        XCTAssertEqual(saved.priority, 7)
        XCTAssertEqual(saved.matching, original.matching)
        XCTAssertEqual(saved.action, original.action)
        XCTAssertEqual(saved.limits, original.limits)
    }

    func testDuplicateIsNewRuleThatWins() {
        let original = MockRule(name: "Empty", isEnabled: false, priority: 2, matching: .url("*/a*"), action: .error(.timeout))
        let copy = MockDraft.duplicate(of: original).rule

        XCTAssertNotEqual(copy.id, original.id)
        XCTAssertTrue(copy.isEnabled)
        XCTAssertGreaterThan(copy.priority, original.priority)
        XCTAssertEqual(copy.action, original.action)
    }

    func testMockWithoutAddressIsNotValid() {
        var draft = MockDraft()
        XCTAssertFalse(draft.isValid)
        draft.path = "  "
        XCTAssertFalse(draft.isValid)
        draft.path = "/v1"
        XCTAssertTrue(draft.isValid)
        // Адрес введён, но выбран другой способ сравнения
        draft.address = .pattern
        XCTAssertFalse(draft.isValid)
    }

    // MARK: - Тело

    func testHighlighterTellsKeysFromValues() {
        let text = #"{"ключ \" 1" : "a:b", "n": -1.5e3, "t": true}"#
        let spans = JSONHighlighter.spans(in: text).map { span in
            (String(text[Range(span.range, in: text)!]), span.kind)
        }
        XCTAssertEqual(spans.map(\.0), [#""ключ \" 1""#, #""a:b""#, #""n""#, "-1.5e3", #""t""#, "true"])
        XCTAssertEqual(spans.map(\.1), [.key, .string, .key, .number, .key, .literal])
    }

    func testHighlighterSurvivesBrokenJSON() {
        XCTAssertEqual(JSONHighlighter.spans(in: #""abc\"#).count, 1)
        XCTAssertTrue(JSONHighlighter.spans(in: "").isEmpty)
    }

    func testLongBodyIsCutByLinesAndByLength() {
        let lines = BodyText(Array(repeating: "я", count: 500).joined(separator: "\n"), isJSON: false)
        XCTAssertTrue(lines.isTruncated)
        XCTAssertEqual(lines.lineCount, 500)
        XCTAssertEqual(lines.preview.split(separator: "\n").count, 120)

        let oneLine = BodyText(String(repeating: "я", count: 50_000), isJSON: false)
        XCTAssertTrue(oneLine.isTruncated)
        XCTAssertTrue(oneLine.preview.allSatisfy { $0 == "я" })

        XCTAssertFalse(BodyText("short", isJSON: false).isTruncated)
    }
}
